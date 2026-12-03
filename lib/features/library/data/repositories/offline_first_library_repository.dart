import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/storage/thumbnail_cache_service.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

/// Offline-first [LibraryRepository] backed by Drift SQLite and a remote
/// [LibraryRepository], queuing failed writes in [SyncOutbox].
class OfflineFirstLibraryRepository implements LibraryRepository {
  OfflineFirstLibraryRepository({
    required this._remote,
    required this._database,
    required this._userId,
    this._thumbnailCache,
    this._onOfflineFallback,
  });

  final LibraryRepository _remote;
  final SaveboxDatabase _database;
  final String _userId;
  final ThumbnailCacheService? _thumbnailCache;
  final void Function(String error)? _onOfflineFallback;

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    try {
      final List<SavedItem> remoteItems = await _remote.fetchItems(query: query);
      final bool isFullSnapshot = query.platform == null &&
          (query.category == null || query.category!.isEmpty) &&
          (query.collectionId == null || query.collectionId!.isEmpty) &&
          !query.favoritesOnly &&
          query.offset == 0;
      await _database.cacheRemoteItems(
        _userId,
        remoteItems,
        pruneMissing: isFullSnapshot && query.includeArchived,
      );
      if (_thumbnailCache != null) {
        for (final SavedItem item in remoteItems.take(15)) {
          unawaited(_thumbnailCache.cacheThumbnailForItem(item));
        }
      }
      return await _database.fetchLocalItems(_userId, query: query);
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        return _database.fetchLocalItems(_userId, query: query);
      }
      rethrow;
    }
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async {
    try {
      final SavedItem? remote = await _remote.fetchItemById(id);
      if (remote != null) {
        await _database.upsertLocalItem(remote);
        if (_thumbnailCache != null) {
          unawaited(_thumbnailCache.cacheThumbnailForItem(remote));
        }
        return await _database.fetchLocalItemById(_userId, id);
      }
      return null;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        return _database.fetchLocalItemById(_userId, id);
      }
      rethrow;
    }
  }

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    final SavedItem? existing = await _database.fetchLocalItemById(_userId, id);
    final SavedItem? optimistic =
        existing == null ? null : _applyPatchLocally(existing, patch);
    if (optimistic != null) {
      await _database.upsertLocalItem(optimistic, syncDirty: true);
    }

    try {
      final SavedItem remoteUpdated = await _remote.updateItem(id, patch);
      await _database.upsertLocalItem(remoteUpdated, syncDirty: false);
      return (await _database.fetchLocalItemById(_userId, id)) ?? remoteUpdated;
    } catch (error) {
      if (_isRecoverableOfflineError(error) && optimistic != null) {
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'saved_item',
          entityId: id,
          operation: 'update',
          payload: SyncEngine.patchToJson(patch),
        );
        _onOfflineFallback?.call(error.toString());
        return optimistic;
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteItem(String id) async {
    await _database.deleteLocalItem(id, soft: true);
    try {
      await _remote.deleteItem(id);
      await _database.deleteLocalItem(id, soft: false);
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'saved_item',
          entityId: id,
          operation: 'delete',
          payload: const <String, dynamic>{},
        );
        _onOfflineFallback?.call(error.toString());
        return;
      }
      rethrow;
    }
  }

  static SavedItem _applyPatchLocally(SavedItem item, SavedItemPatch patch) {
    final Set<String> nextEdited = <String>{
      ...item.editedFields,
      ...patch.touchedMetadataFields,
      if (patch.editedFieldsOverride != null) ...patch.editedFieldsOverride!,
    };
    return SavedItem(
      id: item.id,
      userId: item.userId,
      sourceUrl: item.sourceUrl,
      canonicalUrl: item.canonicalUrl,
      canonicalUrlHash: item.canonicalUrlHash,
      platform: item.platform,
      title: patch.title ?? item.title,
      description:
          patch.clearDescription ? null : (patch.description ?? item.description),
      authorName: item.authorName,
      authorHandle: item.authorHandle,
      thumbnailUrl: item.thumbnailUrl,
      category: patch.clearCategory ? null : (patch.category ?? item.category),
      aiCategory: item.aiCategory,
      aiSummary: item.aiSummary,
      hashtags: patch.hashtags ?? item.hashtags,
      userNotes:
          patch.clearUserNotes ? null : (patch.userNotes ?? item.userNotes),
      editedFields: nextEdited,
      isFavorite: patch.isFavorite ?? item.isFavorite,
      isArchived: patch.isArchived ?? item.isArchived,
      isOfflineAvailable: true,
      savedAt: item.savedAt,
      updatedAt: DateTime.now().toUtc(),
    );
  }

  static bool _isRecoverableOfflineError(Object error) {
    if (error is LibraryConfigurationException) {
      return false;
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is AuthRetryableFetchException) {
      return true;
    }
    if (error is LibraryFailureException || error is PostgrestException) {
      final String msg = error.toString().toLowerCase();
      return msg.contains('socket') ||
          msg.contains('network') ||
          msg.contains('host lookup') ||
          msg.contains('timed out') ||
          msg.contains('connection') ||
          msg.contains('offline');
    }
    return false;
  }
}
