import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/storage/database_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/storage/thumbnail_cache_service.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/collections/data/repositories/supabase_collections_repository.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Snapshot of offline cache & synchronization status.
@immutable
class SyncStatus {
  const SyncStatus({
    required this.connectionState,
    this.isDatabaseReady = false,
    this.pendingOutboxCount = 0,
    this.cachedItemsCount = 0,
    this.isSyncing = false,
    this.lastSyncedAt,
    this.lastError,
  });

  final SyncConnectionState connectionState;
  final bool isDatabaseReady;
  final int pendingOutboxCount;
  final int cachedItemsCount;
  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final String? lastError;

  SyncStatus copyWith({
    SyncConnectionState? connectionState,
    bool? isDatabaseReady,
    int? pendingOutboxCount,
    int? cachedItemsCount,
    bool? isSyncing,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncStatus(
      connectionState: connectionState ?? this.connectionState,
      isDatabaseReady: isDatabaseReady ?? this.isDatabaseReady,
      pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
      cachedItemsCount: cachedItemsCount ?? this.cachedItemsCount,
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncStatus &&
          runtimeType == other.runtimeType &&
          connectionState == other.connectionState &&
          isDatabaseReady == other.isDatabaseReady &&
          pendingOutboxCount == other.pendingOutboxCount &&
          cachedItemsCount == other.cachedItemsCount &&
          isSyncing == other.isSyncing &&
          lastSyncedAt == other.lastSyncedAt &&
          lastError == other.lastError;

  @override
  int get hashCode => Object.hash(
        connectionState,
        isDatabaseReady,
        pendingOutboxCount,
        cachedItemsCount,
        isSyncing,
        lastSyncedAt,
        lastError,
      );
}

/// Coordinates outbox replay, delta pulls, and thumbnail caching between
/// Drift SQLite and remote Supabase repositories.
class SyncEngine {
  SyncEngine({
    required this._database,
    required this._remoteLibrary,
    required this._remoteCollections,
    this._thumbnailCache,
    this.supabaseClient,
  });

  final SaveboxDatabase _database;
  final LibraryRepository _remoteLibrary;
  final CollectionsRepository _remoteCollections;
  final ThumbnailCacheService? _thumbnailCache;
  final SupabaseClient? supabaseClient;

  /// Flushes pending outbox mutations in FIFO order for [userId].
  Future<({int flushed, int remaining, String? lastError})> pushOutbox(
    String userId,
  ) async {
    final List<SyncOutboxData> pending =
        await _database.fetchPendingOutbox(userId);
    int flushed = 0;
    String? lastError;

    for (final SyncOutboxData entry in pending) {
      try {
        await _replayEntry(entry);
        await _database.completeOutboxEntry(entry.id);
        await _database.markEntityClean(
          entityType: entry.entityType,
          entityId: entry.entityId,
        );
        flushed++;
      } catch (error) {
        final String message = error.toString();
        lastError = message;
        await _database.recordOutboxFailure(
          entry.id,
          entry.retryCount + 1,
          message,
        );
      }
    }

    final int remaining = await _database.countPendingOutbox(userId);
    return (flushed: flushed, remaining: remaining, lastError: lastError);
  }

  /// Pulls remote items, collections, and memberships into Drift SQLite while
  /// preserving dirty local changes (`syncDirty == true`).
  Future<void> pullDelta(String userId) async {
    final List<SavedItem> remoteItems = await _remoteLibrary.fetchItems(
      query: const LibraryQuery(includeArchived: true, limit: 500),
    );
    await _database.cacheRemoteItems(userId, remoteItems, pruneMissing: true);

    final List<UserCollection> remoteCollections =
        await _remoteCollections.fetchCollections();
    await _database.cacheRemoteCollections(
      userId,
      remoteCollections,
      pruneMissing: true,
    );

    final List<({String collectionId, String itemId, DateTime addedAt})>
        memberships =
        <({String collectionId, String itemId, DateTime addedAt})>[];
    final SupabaseClient? client = supabaseClient;
    if (client != null && client.auth.currentUser != null) {
      final List<Map<String, dynamic>> rows = await client
          .from('collection_items')
          .select('collection_id, item_id, added_at')
          .eq('user_id', userId);
      for (final Map<String, dynamic> row in rows) {
        final String? cid = row['collection_id'] as String?;
        final String? iid = row['item_id'] as String?;
        if (cid != null && iid != null) {
          memberships.add((
            collectionId: cid,
            itemId: iid,
            addedAt:
                DateTime.tryParse(row['added_at']?.toString() ?? '') ??
                    DateTime.now().toUtc(),
          ));
        }
      }
      await _database.cacheRemoteCollectionMemberships(userId, memberships);
    }

    if (_thumbnailCache != null) {
      for (final SavedItem item in remoteItems.take(25)) {
        await _thumbnailCache.cacheThumbnailForItem(item);
      }
    }

    final DateTime now = DateTime.now().toUtc();
    await _database.saveSyncCursor(
      scope: 'user:$userId',
      lastPulledAt: now,
      lastSyncedAt: now,
    );
  }

  /// Runs a full push-then-pull sync cycle for [userId].
  Future<SyncStatus> syncNow(String userId) async {
    final pushResult = await pushOutbox(userId);
    String? error = pushResult.lastError;
    SyncConnectionState state = pushResult.remaining == 0
        ? SyncConnectionState.synced
        : SyncConnectionState.offline;

    try {
      await pullDelta(userId);
      if (pushResult.remaining == 0) {
        state = SyncConnectionState.synced;
      }
    } catch (pullError) {
      error ??= pullError.toString();
      state = SyncConnectionState.offline;
    }

    final SyncCursor? cursor = await _database.getSyncCursor('user:$userId');
    final int cachedCount = await _database.countCachedItems(userId);
    return SyncStatus(
      connectionState: state,
      isDatabaseReady: true,
      pendingOutboxCount: pushResult.remaining,
      cachedItemsCount: cachedCount,
      lastSyncedAt: cursor?.lastSyncedAt,
      lastError: error,
    );
  }

  Future<void> _replayEntry(SyncOutboxData entry) async {
    final Map<String, dynamic> payload =
        jsonDecode(entry.payloadJson) as Map<String, dynamic>;

    if (entry.entityType == 'saved_item') {
      if (entry.operation == 'update') {
        await _remoteLibrary.updateItem(
          entry.entityId,
          _patchFromJson(payload),
        );
      } else if (entry.operation == 'delete') {
        await _remoteLibrary.deleteItem(entry.entityId);
      }
      return;
    }

    if (entry.entityType == 'collection') {
      if (entry.operation == 'create') {
        await _remoteCollections.createCollection(
          name: payload['name'] as String,
          description: payload['description'] as String?,
          iconName: payload['icon_name'] as String?,
          colorHex: payload['color_hex'] as String?,
        );
      } else if (entry.operation == 'update') {
        await _remoteCollections.updateCollection(
          id: entry.entityId,
          name: payload['name'] as String?,
          description: payload['description'] as String?,
          iconName: payload['icon_name'] as String?,
          colorHex: payload['color_hex'] as String?,
        );
      } else if (entry.operation == 'delete') {
        await _remoteCollections.deleteCollection(entry.entityId);
      }
      return;
    }

    if (entry.entityType == 'collection_item') {
      final String collectionId = payload['collection_id'] as String;
      final String itemId = payload['item_id'] as String;
      if (entry.operation == 'attach') {
        await _remoteCollections.addItemToCollection(
          collectionId: collectionId,
          itemId: itemId,
        );
      } else if (entry.operation == 'detach') {
        await _remoteCollections.removeItemFromCollection(
          collectionId: collectionId,
          itemId: itemId,
        );
      }
    }
  }

  static Map<String, dynamic> patchToJson(SavedItemPatch patch) {
    return <String, dynamic>{
      'title': patch.title,
      'description': patch.description,
      'category': patch.category,
      'hashtags': patch.hashtags,
      'user_notes': patch.userNotes,
      'is_favorite': patch.isFavorite,
      'is_archived': patch.isArchived,
      'clear_description': patch.clearDescription,
      'clear_category': patch.clearCategory,
      'clear_user_notes': patch.clearUserNotes,
    };
  }

  static SavedItemPatch _patchFromJson(Map<String, dynamic> map) {
    final Object? rawTags = map['hashtags'];
    return SavedItemPatch(
      title: map['title'] as String?,
      description: map['description'] as String?,
      category: map['category'] as String?,
      hashtags: rawTags is List<Object?> ? rawTags.whereType<String>().toList() : null,
      userNotes: map['user_notes'] as String?,
      isFavorite: map['is_favorite'] as bool?,
      isArchived: map['is_archived'] as bool?,
      clearDescription: map['clear_description'] as bool? ?? false,
      clearCategory: map['clear_category'] as bool? ?? false,
      clearUserNotes: map['clear_user_notes'] as bool? ?? false,
    );
  }
}

/// Provides [ThumbnailCacheService] when [localDatabaseProvider] is active.
final thumbnailCacheServiceProvider = Provider<ThumbnailCacheService?>((Ref ref) {
  final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
  if (db == null) {
    return null;
  }
  final ThumbnailCacheService service = ThumbnailCacheService(database: db);
  ref.onDispose(service.dispose);
  return service;
});

/// Provides [SyncEngine] when [localDatabaseProvider] is active.
final syncEngineProvider = Provider<SyncEngine?>((Ref ref) {
  final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
  if (db == null) {
    return null;
  }
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return SyncEngine(
    database: db,
    remoteLibrary: SupabaseLibraryRepository(client),
    remoteCollections: SupabaseCollectionsRepository(client),
    thumbnailCache: ref.watch(thumbnailCacheServiceProvider),
    supabaseClient: client,
  );
});

/// Exposes reactive [SyncStatus] and manual synchronization controls.
class SyncController extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState auth = ref.watch(authSessionStateProvider);

    if (db == null) {
      return SyncStatus(
        connectionState: AppConfig.isCloudConfigured || isCloudConfigured
            ? (auth.isAuthenticated
                ? SyncConnectionState.synced
                : SyncConnectionState.localOnly)
            : SyncConnectionState.notConfigured,
        isDatabaseReady: false,
      );
    }

    final String? userId = auth.user?.id;
    if (userId != null) {
      Future<void>.microtask(() => refreshStatus(userId));
    }

    return SyncStatus(
      connectionState: isCloudConfigured
          ? (auth.isAuthenticated
              ? SyncConnectionState.synced
              : SyncConnectionState.localOnly)
          : SyncConnectionState.localOnly,
      isDatabaseReady: true,
    );
  }

  /// Refreshes cached counts and outbox depth from Drift SQLite.
  Future<void> refreshStatus([String? overrideUserId]) async {
    final SaveboxDatabase? db = ref.read(localDatabaseProvider);
    if (db == null) return;
    final String? userId =
        overrideUserId ?? ref.read(authSessionStateProvider).user?.id;
    if (userId == null) return;

    final int pending = await db.countPendingOutbox(userId);
    final int cached = await db.countCachedItems(userId);
    final SyncCursor? cursor = await db.getSyncCursor('user:$userId');
    if (!ref.mounted) return;

    state = state.copyWith(
      isDatabaseReady: true,
      pendingOutboxCount: pending,
      cachedItemsCount: cached,
      lastSyncedAt: cursor?.lastSyncedAt,
      connectionState: pending > 0
          ? SyncConnectionState.offline
          : (ref.read(cloudConfiguredProvider)
              ? SyncConnectionState.synced
              : SyncConnectionState.localOnly),
    );
  }

  /// Records an offline/network fallback state when a remote call fails.
  Future<void> markOfflinePending(String userId, String errorMessage) async {
    final SaveboxDatabase? db = ref.read(localDatabaseProvider);
    if (db == null) return;
    final int pending = await db.countPendingOutbox(userId);
    final int cached = await db.countCachedItems(userId);
    if (!ref.mounted) return;
    state = state.copyWith(
      isDatabaseReady: true,
      connectionState: SyncConnectionState.offline,
      pendingOutboxCount: pending,
      cachedItemsCount: cached,
      lastError: errorMessage,
    );
  }

  /// Executes a full push/pull synchronization cycle for the active user.
  Future<SyncStatus> syncNow() async {
    final SyncEngine? engine = ref.read(syncEngineProvider);
    final AuthSessionState auth = ref.read(authSessionStateProvider);
    final String? userId = auth.user?.id;
    if (engine == null || userId == null) {
      return state;
    }

    state = state.copyWith(
      isSyncing: true,
      connectionState: SyncConnectionState.syncing,
      clearError: true,
    );

    final SyncStatus next = await engine.syncNow(userId);
    if (!ref.mounted) return next;
    state = next;
    return next;
  }
}

/// Exposes [SyncController] to Dashboard, Library, and Settings UI.
final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);
