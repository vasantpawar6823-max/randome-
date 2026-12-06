import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';

class _FlakyLibraryRepository implements LibraryRepository {
  final Map<String, SavedItem> store = <String, SavedItem>{};
  final Set<String> failingIds = <String>{};

  @override
  Future<void> deleteItem(String id) async {
    if (failingIds.contains(id)) {
      throw const SocketException('Temporary failure deleting item');
    }
    store.remove(id);
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async => store[id];

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async =>
      store.values.toList();

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    if (failingIds.contains(id)) {
      throw const SocketException('Temporary failure updating item');
    }
    final SavedItem existing = store[id]!;
    final SavedItem updated = existing.copyWith(
      title: patch.title ?? existing.title,
      category: patch.category ?? existing.category,
      editedFields: <String>{
        ...existing.editedFields,
        ...patch.touchedMetadataFields,
      },
    );
    store[id] = updated;
    return updated;
  }
}

class _StubCollectionsRepository implements CollectionsRepository {
  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) async {}

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    return UserCollection(
      id: 'col-1',
      userId: 'u1',
      name: name,
      createdAt: DateTime.utc(2026, 12, 6),
    );
  }

  @override
  Future<void> deleteCollection(String id) async {}

  @override
  Future<UserCollection?> fetchCollectionById(String id) async => null;

  @override
  Future<List<UserCollection>> fetchCollections() async => const <UserCollection>[];

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async =>
      const <String>[];

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {}

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    return UserCollection(
      id: id,
      userId: 'u1',
      name: name ?? 'Updated',
      createdAt: DateTime.utc(2026, 12, 6),
    );
  }
}

void main() {
  late SaveboxDatabase db;
  late _FlakyLibraryRepository remoteLib;
  late SyncEngine engine;

  setUp(() {
    db = SaveboxDatabase(NativeDatabase.memory());
    remoteLib = _FlakyLibraryRepository();
    engine = SyncEngine(
      database: db,
      remoteLibrary: remoteLib,
      remoteCollections: _StubCollectionsRepository(),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('records retryCount on transient failure and completes on retry', () async {
    remoteLib.store['item-1'] = SavedItem(
      id: 'item-1',
      userId: 'u1',
      sourceUrl: 'https://example.com/1',
      platform: SocialPlatform.website,
      title: 'Original 1',
      savedAt: DateTime.utc(2026, 12, 6),
    );
    remoteLib.store['item-2'] = SavedItem(
      id: 'item-2',
      userId: 'u1',
      sourceUrl: 'https://example.com/2',
      platform: SocialPlatform.website,
      title: 'Original 2',
      savedAt: DateTime.utc(2026, 12, 6),
    );
    await db.cacheRemoteItems('u1', remoteLib.store.values.toList());

    await db.enqueueOutbox(
      userId: 'u1',
      entityType: 'saved_item',
      entityId: 'item-1',
      operation: 'update',
      payload: SyncEngine.patchToJson(const SavedItemPatch(title: 'Retry Title 1')),
    );
    await db.enqueueOutbox(
      userId: 'u1',
      entityType: 'saved_item',
      entityId: 'item-2',
      operation: 'update',
      payload: SyncEngine.patchToJson(const SavedItemPatch(title: 'Clean Title 2')),
    );

    // Fail item-1 while allowing item-2 to replay cleanly.
    remoteLib.failingIds.add('item-1');
    final SyncStatus partialStatus = await engine.syncNow('u1');

    expect(partialStatus.connectionState, SyncConnectionState.offline);
    expect(partialStatus.pendingOutboxCount, 1);
    expect(partialStatus.lastError, contains('Temporary failure updating item'));
    expect(remoteLib.store['item-2']?.title, 'Clean Title 2');

    final List<SyncOutboxData> pendingAfterFail = await db.fetchPendingOutbox('u1');
    expect(pendingAfterFail.single.entityId, 'item-1');
    expect(pendingAfterFail.single.retryCount, 1);

    // Clear fault and re-sync.
    remoteLib.failingIds.clear();
    final SyncStatus recoveredStatus = await engine.syncNow('u1');

    expect(recoveredStatus.connectionState, SyncConnectionState.synced);
    expect(recoveredStatus.pendingOutboxCount, 0);
    expect(remoteLib.store['item-1']?.title, 'Retry Title 1');
  });

  test('pullDelta preserves local syncDirty user edits until outbox flushes', () async {
    final SavedItem initialRemote = SavedItem(
      id: 'item-dirty',
      userId: 'u1',
      sourceUrl: 'https://example.com/dirty',
      platform: SocialPlatform.website,
      title: 'Remote Old Title',
      category: 'General',
      savedAt: DateTime.utc(2026, 12, 6),
    );
    remoteLib.store['item-dirty'] = initialRemote;

    // Store a dirty local edit before pull.
    await db.upsertLocalItem(
      initialRemote.copyWith(
        title: 'Local Offline Title',
        editedFields: const <String>{'title'},
      ),
      syncDirty: true,
    );

    // Simulate remote side changing title while local row is still dirty.
    remoteLib.store['item-dirty'] = initialRemote.copyWith(
      title: 'Stale Server Overwrite Attempt',
    );
    await engine.pullDelta('u1');

    final SavedItem? localAfterPull = await db.fetchLocalItemById('u1', 'item-dirty');
    expect(localAfterPull?.title, 'Local Offline Title');
    expect(localAfterPull?.editedFields, contains('title'));
  });
}
