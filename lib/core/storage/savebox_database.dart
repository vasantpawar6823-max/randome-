import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';

part 'savebox_database.g.dart';

/// Offline SQLite mirror of `public.saved_items`.
class LocalSavedItems extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get sourceUrl => text()();
  TextColumn get canonicalUrl => text().nullable()();
  TextColumn get canonicalUrlHash => text().nullable()();
  TextColumn get platform => text().withDefault(const Constant('website'))();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get description => text().nullable()();
  TextColumn get authorName => text().nullable()();
  TextColumn get authorHandle => text().nullable()();
  TextColumn get thumbnailUrl => text().nullable()();
  TextColumn get localThumbnailPath => text().nullable()();
  TextColumn get category => text().nullable()();
  TextColumn get aiCategory => text().nullable()();
  TextColumn get aiSummary => text().nullable()();
  TextColumn get hashtagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get userNotes => text().nullable()();
  TextColumn get editedFieldsJson => text().withDefault(const Constant('[]'))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get savedAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get syncDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Offline SQLite mirror of `public.collections`.
class LocalCollections extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get iconName => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get syncDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Offline SQLite mirror of `public.collection_items`.
class LocalCollectionItems extends Table {
  TextColumn get collectionId => text()();
  TextColumn get itemId => text()();
  TextColumn get userId => text()();
  DateTimeColumn get addedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get syncDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {collectionId, itemId};
}

/// Queued offline mutations awaiting synchronization to Supabase.
class SyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get userId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
}

/// Persists delta sync timestamps per user scope.
class SyncCursors extends Table {
  TextColumn get scope => text()();
  DateTimeColumn get lastPulledAt => dateTime().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {scope};
}

/// Drift SQLite database providing offline persistence and sync outbox queues.
@DriftDatabase(
  tables: [
    LocalSavedItems,
    LocalCollections,
    LocalCollectionItems,
    SyncOutbox,
    SyncCursors,
  ],
)
class SaveboxDatabase extends _$SaveboxDatabase {
  SaveboxDatabase(super.e);

  /// Opens the persistent on-device SQLite database for mobile/desktop runtime.
  SaveboxDatabase.open() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'savebox_offline',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }

  /// Replaces cached items for [userId] with a fresh remote snapshot while
  /// preserving any rows that still have `syncDirty == true`.
  Future<void> cacheRemoteItems(
    String userId,
    List<SavedItem> remoteItems, {
    bool pruneMissing = true,
  }) async {
    await transaction(() async {
      final List<LocalSavedItem> existingRows = await (select(localSavedItems)
            ..where((LocalSavedItems t) => t.userId.equals(userId)))
          .get();
      final Map<String, LocalSavedItem> existingById = <String, LocalSavedItem>{
        for (final LocalSavedItem row in existingRows) row.id: row,
      };
      final Set<String> remoteIds = <String>{};

      for (final SavedItem item in remoteItems) {
        remoteIds.add(item.id);
        final LocalSavedItem? existing = existingById[item.id];
        if (existing != null && existing.syncDirty) {
          // Keep unsynced local edits until outbox flushes and merges cleanly.
          continue;
        }
        await into(localSavedItems).insertOnConflictUpdate(
          _savedItemToCompanion(
            item,
            localThumbnailPath: existing?.localThumbnailPath,
            syncDirty: false,
          ),
        );
      }

      if (pruneMissing) {
        for (final LocalSavedItem row in existingRows) {
          if (!remoteIds.contains(row.id) && !row.syncDirty) {
            await (delete(localSavedItems)
                  ..where((LocalSavedItems t) => t.id.equals(row.id)))
                .go();
          }
        }
      }
    });
  }

  /// Upserts a single [SavedItem] into local SQLite cache.
  Future<void> upsertLocalItem(
    SavedItem item, {
    bool syncDirty = false,
    String? localThumbnailPath,
  }) async {
    final LocalSavedItem? existing = await (select(localSavedItems)
          ..where((LocalSavedItems t) => t.id.equals(item.id)))
        .getSingleOrNull();
    await into(localSavedItems).insertOnConflictUpdate(
      _savedItemToCompanion(
        item,
        localThumbnailPath: localThumbnailPath ?? existing?.localThumbnailPath,
        syncDirty: syncDirty,
      ),
    );
  }

  /// Updates [localThumbnailPath] for [itemId] when thumbnail caching succeeds.
  Future<void> setLocalThumbnailPath(String itemId, String localPath) async {
    await (update(localSavedItems)
          ..where((LocalSavedItems t) => t.id.equals(itemId)))
        .write(
      LocalSavedItemsCompanion(
        localThumbnailPath: Value<String?>(localPath),
      ),
    );
  }

  /// Soft-deletes or permanently removes a locally cached item.
  Future<void> deleteLocalItem(String itemId, {bool soft = false}) async {
    if (soft) {
      await (update(localSavedItems)
            ..where((LocalSavedItems t) => t.id.equals(itemId)))
          .write(
        LocalSavedItemsCompanion(
          deletedAt: Value<DateTime?>(DateTime.now().toUtc()),
          syncDirty: const Value<bool>(true),
        ),
      );
      return;
    }
    await (delete(localSavedItems)
          ..where((LocalSavedItems t) => t.id.equals(itemId)))
        .go();
  }

  /// Reads cached [SavedItem]s for [userId] applying [query] filters & sorting.
  Future<List<SavedItem>> fetchLocalItems(
    String userId, {
    LibraryQuery query = const LibraryQuery(),
  }) async {
    Set<String>? collectionItemIds;
    final String? collectionId = query.collectionId?.trim();
    if (collectionId != null && collectionId.isNotEmpty) {
      final List<LocalCollectionItem> memberships = await (select(
            localCollectionItems,
          )..where(
              (LocalCollectionItems t) =>
                  t.userId.equals(userId) &
                  t.collectionId.equals(collectionId) &
                  t.deletedAt.isNull(),
            ))
          .get();
      collectionItemIds =
          memberships.map((LocalCollectionItem m) => m.itemId).toSet();
      if (collectionItemIds.isEmpty) {
        return const <SavedItem>[];
      }
    }

    final SimpleSelectStatement<$LocalSavedItemsTable, LocalSavedItem> stmt =
        select(localSavedItems)
          ..where((LocalSavedItems t) {
            Expression<bool> predicate =
                t.userId.equals(userId) & t.deletedAt.isNull();
            if (collectionItemIds != null) {
              predicate = predicate & t.id.isIn(collectionItemIds);
            }
            if (query.platform != null) {
              predicate = predicate & t.platform.equals(query.platform!.id);
            }
            final String? category = query.category?.trim();
            if (category != null && category.isNotEmpty) {
              predicate = predicate & t.category.equals(category);
            }
            if (query.favoritesOnly) {
              predicate = predicate & t.isFavorite.equals(true);
            }
            if (!query.includeArchived) {
              predicate = predicate & t.isArchived.equals(false);
            }
            return predicate;
          });

    switch (query.sortOrder) {
      case LibrarySortOrder.newestFirst:
        stmt.orderBy([
          (LocalSavedItems t) => OrderingTerm.desc(t.savedAt),
        ]);
      case LibrarySortOrder.oldestFirst:
        stmt.orderBy([
          (LocalSavedItems t) => OrderingTerm.asc(t.savedAt),
        ]);
      case LibrarySortOrder.titleAscending:
        stmt.orderBy([
          (LocalSavedItems t) => OrderingTerm.asc(t.title.lower()),
        ]);
    }

    final int safeLimit = query.limit < 1 ? 50 : query.limit;
    final int safeOffset = query.offset < 0 ? 0 : query.offset;
    stmt.limit(safeLimit, offset: safeOffset);

    final List<LocalSavedItem> rows = await stmt.get();
    return rows.map(_rowToSavedItem).toList();
  }

  /// Fetches a single cached [SavedItem] by [id] for [userId].
  Future<SavedItem?> fetchLocalItemById(String userId, String id) async {
    final LocalSavedItem? row = await (select(localSavedItems)
          ..where(
            (LocalSavedItems t) =>
                t.id.equals(id) & t.userId.equals(userId) & t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    return row == null ? null : _rowToSavedItem(row);
  }

  /// Runs offline keyword matching over locally cached items when offline.
  Future<List<SavedItem>> searchLocalItems(
    String userId,
    String queryText, {
    SocialPlatform? platform,
    String? category,
    String? collectionId,
    int limit = 25,
  }) async {
    final List<SavedItem> candidates = await fetchLocalItems(
      userId,
      query: LibraryQuery(
        platform: platform,
        category: category,
        collectionId: collectionId,
        includeArchived: true,
        limit: 500,
      ),
    );

    final List<String> tokens = queryText
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return const <SavedItem>[];
    }

    final List<SavedItem> matches = <SavedItem>[];
    for (final SavedItem item in candidates) {
      final String haystack = <String>[
        item.title,
        item.description ?? '',
        item.aiSummary ?? '',
        item.category ?? '',
        item.aiCategory ?? '',
        item.userNotes ?? '',
        item.authorName ?? '',
        item.authorHandle ?? '',
        item.hashtags.join(' '),
      ].join(' ').toLowerCase();

      if (tokens.every(haystack.contains)) {
        matches.add(item);
        if (matches.length >= limit) {
          break;
        }
      }
    }
    return matches;
  }

  /// Caches collections and item counts for [userId].
  Future<void> cacheRemoteCollections(
    String userId,
    List<UserCollection> collections, {
    bool pruneMissing = true,
  }) async {
    await transaction(() async {
      final List<LocalCollection> existingRows = await (select(localCollections)
            ..where((LocalCollections t) => t.userId.equals(userId)))
          .get();
      final Map<String, LocalCollection> existingById =
          <String, LocalCollection>{
        for (final LocalCollection row in existingRows) row.id: row,
      };
      final Set<String> remoteIds = <String>{};

      for (final UserCollection col in collections) {
        remoteIds.add(col.id);
        final LocalCollection? existing = existingById[col.id];
        if (existing != null && existing.syncDirty) {
          continue;
        }
        await into(localCollections).insertOnConflictUpdate(
          _collectionToCompanion(col, syncDirty: false),
        );
      }

      if (pruneMissing) {
        for (final LocalCollection row in existingRows) {
          if (!remoteIds.contains(row.id) && !row.syncDirty) {
            await (delete(localCollections)
                  ..where((LocalCollections t) => t.id.equals(row.id)))
                .go();
          }
        }
      }
    });
  }

  /// Upserts a single [UserCollection] into local SQLite cache.
  Future<void> upsertLocalCollection(
    UserCollection collection, {
    bool syncDirty = false,
  }) async {
    await into(localCollections).insertOnConflictUpdate(
      _collectionToCompanion(collection, syncDirty: syncDirty),
    );
  }

  /// Soft-deletes or removes a locally cached collection.
  Future<void> deleteLocalCollection(
    String collectionId, {
    bool soft = false,
  }) async {
    if (soft) {
      await (update(localCollections)
            ..where((LocalCollections t) => t.id.equals(collectionId)))
          .write(
        LocalCollectionsCompanion(
          deletedAt: Value<DateTime?>(DateTime.now().toUtc()),
          syncDirty: const Value<bool>(true),
        ),
      );
      return;
    }
    await (delete(localCollections)
          ..where((LocalCollections t) => t.id.equals(collectionId)))
        .go();
  }

  /// Reads cached [UserCollection]s with live item counts for [userId].
  Future<List<UserCollection>> fetchLocalCollections(String userId) async {
    final List<LocalCollection> rows = await (select(localCollections)
          ..where(
            (LocalCollections t) =>
                t.userId.equals(userId) & t.deletedAt.isNull(),
          )
          ..orderBy([(LocalCollections t) => OrderingTerm.asc(t.name.lower())]))
        .get();

    final List<LocalCollectionItem> memberships = await (select(
          localCollectionItems,
        )..where(
            (LocalCollectionItems t) =>
                t.userId.equals(userId) & t.deletedAt.isNull(),
          ))
        .get();

    final Map<String, int> counts = <String, int>{};
    for (final LocalCollectionItem membership in memberships) {
      counts[membership.collectionId] =
          (counts[membership.collectionId] ?? 0) + 1;
    }

    return rows
        .map(
          (LocalCollection row) => UserCollection(
            id: row.id,
            userId: row.userId,
            name: row.name,
            description: row.description,
            iconName: row.iconName,
            colorHex: row.colorHex,
            itemCount: counts[row.id] ?? 0,
            createdAt: row.createdAt,
            updatedAt: row.updatedAt,
          ),
        )
        .toList();
  }

  /// Caches collection-item memberships for [userId].
  Future<void> cacheRemoteCollectionMemberships(
    String userId,
    List<({String collectionId, String itemId, DateTime addedAt})> memberships,
  ) async {
    await transaction(() async {
      await (delete(localCollectionItems)
            ..where(
              (LocalCollectionItems t) =>
                  t.userId.equals(userId) & t.syncDirty.equals(false),
            ))
          .go();
      for (final m in memberships) {
        await into(localCollectionItems).insertOnConflictUpdate(
          LocalCollectionItemsCompanion(
            collectionId: Value<String>(m.collectionId),
            itemId: Value<String>(m.itemId),
            userId: Value<String>(userId),
            addedAt: Value<DateTime>(m.addedAt),
            deletedAt: const Value<DateTime?>(null),
            syncDirty: const Value<bool>(false),
          ),
        );
      }
    });
  }

  /// Upserts or soft-deletes a local collection-item membership.
  Future<void> setLocalCollectionMembership({
    required String userId,
    required String collectionId,
    required String itemId,
    required bool present,
    bool syncDirty = false,
  }) async {
    if (present) {
      await into(localCollectionItems).insertOnConflictUpdate(
        LocalCollectionItemsCompanion(
          collectionId: Value<String>(collectionId),
          itemId: Value<String>(itemId),
          userId: Value<String>(userId),
          addedAt: Value<DateTime>(DateTime.now().toUtc()),
          deletedAt: const Value<DateTime?>(null),
          syncDirty: Value<bool>(syncDirty),
        ),
      );
      return;
    }

    if (syncDirty) {
      await (update(localCollectionItems)
            ..where(
              (LocalCollectionItems t) =>
                  t.collectionId.equals(collectionId) & t.itemId.equals(itemId),
            ))
          .write(
        LocalCollectionItemsCompanion(
          deletedAt: Value<DateTime?>(DateTime.now().toUtc()),
          syncDirty: const Value<bool>(true),
        ),
      );
      return;
    }

    await (delete(localCollectionItems)
          ..where(
            (LocalCollectionItems t) =>
                t.collectionId.equals(collectionId) & t.itemId.equals(itemId),
          ))
        .go();
  }

  /// Returns locally cached collection IDs linked to [itemId].
  Future<Set<String>> fetchLocalItemCollectionIds(
    String userId,
    String itemId,
  ) async {
    final List<LocalCollectionItem> rows = await (select(localCollectionItems)
          ..where(
            (LocalCollectionItems t) =>
                t.userId.equals(userId) &
                t.itemId.equals(itemId) &
                t.deletedAt.isNull(),
          ))
        .get();
    return rows.map((LocalCollectionItem r) => r.collectionId).toSet();
  }

  /// Returns locally cached [SavedItem]s inside [collectionId].
  Future<List<SavedItem>> fetchLocalItemsInCollection(
    String userId,
    String collectionId,
  ) {
    return fetchLocalItems(
      userId,
      query: LibraryQuery(
        collectionId: collectionId,
        includeArchived: true,
        limit: 500,
      ),
    );
  }

  /// Appends a mutation to the persistent [SyncOutbox].
  Future<int> enqueueOutbox({
    required String userId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
  }) {
    return into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        userId: userId,
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        payloadJson: jsonEncode(payload),
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Lists pending outbox mutations in FIFO order for [userId].
  Future<List<SyncOutboxData>> fetchPendingOutbox(String userId) {
    return (select(syncOutbox)
          ..where((SyncOutbox t) => t.userId.equals(userId))
          ..orderBy([(SyncOutbox t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  /// Counts pending outbox items for [userId].
  Future<int> countPendingOutbox(String userId) async {
    final List<SyncOutboxData> rows = await fetchPendingOutbox(userId);
    return rows.length;
  }

  /// Counts total non-deleted cached items for [userId].
  Future<int> countCachedItems(String userId) async {
    final List<LocalSavedItem> rows = await (select(localSavedItems)
          ..where(
            (LocalSavedItems t) =>
                t.userId.equals(userId) & t.deletedAt.isNull(),
          ))
        .get();
    return rows.length;
  }

  /// Removes a completed outbox entry by [outboxId].
  Future<void> completeOutboxEntry(int outboxId) async {
    await (delete(syncOutbox)..where((SyncOutbox t) => t.id.equals(outboxId)))
        .go();
  }

  /// Marks an entity clean (`syncDirty = false`) after remote sync succeeds.
  Future<void> markEntityClean({
    required String entityType,
    required String entityId,
  }) async {
    switch (entityType) {
      case 'saved_item':
        await (update(localSavedItems)
              ..where((LocalSavedItems t) => t.id.equals(entityId)))
            .write(const LocalSavedItemsCompanion(syncDirty: Value<bool>(false)));
      case 'collection':
        await (update(localCollections)
              ..where((LocalCollections t) => t.id.equals(entityId)))
            .write(
          const LocalCollectionsCompanion(syncDirty: Value<bool>(false)),
        );
      case 'collection_item':
        final List<String> parts = entityId.split('::');
        if (parts.length == 2) {
          await (update(localCollectionItems)
                ..where(
                  (LocalCollectionItems t) =>
                      t.collectionId.equals(parts[0]) &
                      t.itemId.equals(parts[1]),
                ))
              .write(
            const LocalCollectionItemsCompanion(syncDirty: Value<bool>(false)),
          );
        }
    }
  }

  /// Records a retry attempt and error message on an outbox entry.
  Future<void> recordOutboxFailure(
    int outboxId,
    int nextRetryCount,
    String errorMessage,
  ) async {
    await (update(syncOutbox)..where((SyncOutbox t) => t.id.equals(outboxId)))
        .write(
      SyncOutboxCompanion(
        retryCount: Value<int>(nextRetryCount),
        lastError: Value<String?>(errorMessage),
      ),
    );
  }

  /// Reads the last sync cursor for [scope].
  Future<SyncCursor?> getSyncCursor(String scope) {
    return (select(syncCursors)..where((SyncCursors t) => t.scope.equals(scope)))
        .getSingleOrNull();
  }

  /// Updates the last sync cursor timestamps for [scope].
  Future<void> saveSyncCursor({
    required String scope,
    DateTime? lastPulledAt,
    DateTime? lastSyncedAt,
  }) async {
    final SyncCursor? existing = await getSyncCursor(scope);
    await into(syncCursors).insertOnConflictUpdate(
      SyncCursorsCompanion(
        scope: Value<String>(scope),
        lastPulledAt: Value<DateTime?>(lastPulledAt ?? existing?.lastPulledAt),
        lastSyncedAt: Value<DateTime?>(lastSyncedAt ?? existing?.lastSyncedAt),
      ),
    );
  }

  LocalSavedItemsCompanion _savedItemToCompanion(
    SavedItem item, {
    required String? localThumbnailPath,
    required bool syncDirty,
  }) {
    return LocalSavedItemsCompanion(
      id: Value<String>(item.id),
      userId: Value<String>(item.userId),
      sourceUrl: Value<String>(item.sourceUrl),
      canonicalUrl: Value<String?>(item.canonicalUrl),
      canonicalUrlHash: Value<String?>(item.canonicalUrlHash),
      platform: Value<String>(item.platform.id),
      title: Value<String>(item.title),
      description: Value<String?>(item.description),
      authorName: Value<String?>(item.authorName),
      authorHandle: Value<String?>(item.authorHandle),
      thumbnailUrl: Value<String?>(item.thumbnailUrl),
      localThumbnailPath: Value<String?>(localThumbnailPath),
      category: Value<String?>(item.category),
      aiCategory: Value<String?>(item.aiCategory),
      aiSummary: Value<String?>(item.aiSummary),
      hashtagsJson: Value<String>(jsonEncode(item.hashtags)),
      userNotes: Value<String?>(item.userNotes),
      editedFieldsJson: Value<String>(jsonEncode(item.editedFields.toList())),
      isFavorite: Value<bool>(item.isFavorite),
      isArchived: Value<bool>(item.isArchived),
      savedAt: Value<DateTime>(item.savedAt),
      updatedAt: Value<DateTime?>(item.updatedAt),
      deletedAt: const Value<DateTime?>(null),
      syncDirty: Value<bool>(syncDirty),
    );
  }

  LocalCollectionsCompanion _collectionToCompanion(
    UserCollection col, {
    required bool syncDirty,
  }) {
    return LocalCollectionsCompanion(
      id: Value<String>(col.id),
      userId: Value<String>(col.userId),
      name: Value<String>(col.name),
      description: Value<String?>(col.description),
      iconName: Value<String?>(col.iconName),
      colorHex: Value<String?>(col.colorHex),
      createdAt: Value<DateTime>(col.createdAt),
      updatedAt: Value<DateTime?>(col.updatedAt),
      deletedAt: const Value<DateTime?>(null),
      syncDirty: Value<bool>(syncDirty),
    );
  }

  SavedItem _rowToSavedItem(LocalSavedItem row) {
    final List<String> hashtags = _decodeStringList(row.hashtagsJson);
    final Set<String> editedFields = _decodeStringList(row.editedFieldsJson).toSet();
    return SavedItem(
      id: row.id,
      userId: row.userId,
      sourceUrl: row.sourceUrl,
      canonicalUrl: row.canonicalUrl,
      canonicalUrlHash: row.canonicalUrlHash,
      platform: SocialPlatform.fromId(row.platform),
      title: row.title,
      description: row.description,
      authorName: row.authorName,
      authorHandle: row.authorHandle,
      thumbnailUrl: row.localThumbnailPath ?? row.thumbnailUrl,
      category: row.category,
      aiCategory: row.aiCategory,
      aiSummary: row.aiSummary,
      hashtags: hashtags,
      userNotes: row.userNotes,
      editedFields: editedFields,
      isFavorite: row.isFavorite,
      isArchived: row.isArchived,
      isOfflineAvailable: true,
      savedAt: row.savedAt,
      updatedAt: row.updatedAt,
    );
  }

  static List<String> _decodeStringList(String rawJson) {
    try {
      final Object? decoded = jsonDecode(rawJson);
      if (decoded is List<Object?>) {
        return decoded.whereType<String>().toList();
      }
    } on FormatException {
      // Ignore malformed JSON in local cache fallback.
    }
    return const <String>[];
  }
}
