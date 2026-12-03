import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/collections/data/repositories/offline_first_collections_repository.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/dashboard/data/repositories/offline_first_dashboard_repository.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:savebox/features/library/data/repositories/offline_first_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/search/data/repositories/offline_first_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';

class _ToggleableRemoteLibrary implements LibraryRepository {
  bool isOffline = false;
  final Map<String, SavedItem> store = <String, SavedItem>{};

  @override
  Future<void> deleteItem(String id) async {
    if (isOffline) throw const SocketException('Offline');
    store.remove(id);
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async {
    if (isOffline) throw const SocketException('Offline');
    return store[id];
  }

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    if (isOffline) throw const SocketException('Offline');
    return store.values.toList();
  }

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    if (isOffline) throw const SocketException('Offline');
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

class _ToggleableRemoteCollections implements CollectionsRepository {
  bool isOffline = false;
  final Map<String, UserCollection> store = <String, UserCollection>{};

  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) async {
    if (isOffline) throw const SocketException('Offline');
  }

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    if (isOffline) throw const SocketException('Offline');
    final UserCollection created = UserCollection(
      id: 'remote-col-${store.length + 1}',
      userId: 'u1',
      name: name,
      description: description,
      createdAt: DateTime.utc(2026, 12, 3),
    );
    store[created.id] = created;
    return created;
  }

  @override
  Future<void> deleteCollection(String id) async {
    if (isOffline) throw const SocketException('Offline');
    store.remove(id);
  }

  @override
  Future<UserCollection?> fetchCollectionById(String id) async {
    if (isOffline) throw const SocketException('Offline');
    return store[id];
  }

  @override
  Future<List<UserCollection>> fetchCollections() async {
    if (isOffline) throw const SocketException('Offline');
    return store.values.toList();
  }

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async {
    if (isOffline) throw const SocketException('Offline');
    return const <String>[];
  }

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {
    if (isOffline) throw const SocketException('Offline');
  }

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    if (isOffline) throw const SocketException('Offline');
    final UserCollection existing = store[id]!;
    final UserCollection updated = existing.copyWith(name: name ?? existing.name);
    store[id] = updated;
    return updated;
  }
}

class _FailingSearchRemote implements SearchRepository {
  @override
  Future<List<SearchResult>> search(SearchQuery query) async {
    throw const SocketException('Offline');
  }
}

class _FailingDashboardRemote implements DashboardRepository {
  @override
  Future<DashboardOverview> fetchOverview({SocialPlatform? platformFilter}) async {
    throw const SocketException('Offline');
  }
}

void main() {
  late SaveboxDatabase db;
  late _ToggleableRemoteLibrary remoteLib;
  late _ToggleableRemoteCollections remoteCols;

  setUp(() {
    db = SaveboxDatabase(NativeDatabase.memory());
    remoteLib = _ToggleableRemoteLibrary();
    remoteCols = _ToggleableRemoteCollections();
  });

  tearDown(() async {
    await db.close();
  });

  test('reads offline cache, queues offline mutations, and syncs on reconnect', () async {
    remoteLib.store['item-1'] = SavedItem(
      id: 'item-1',
      userId: 'u1',
      sourceUrl: 'https://x.com/dart_lang/status/1',
      platform: SocialPlatform.x,
      title: 'Dart Null Safety',
      savedAt: DateTime.utc(2026, 12, 3),
    );

    final OfflineFirstLibraryRepository offlineLib = OfflineFirstLibraryRepository(
      remote: remoteLib,
      database: db,
      userId: 'u1',
    );
    final OfflineFirstCollectionsRepository offlineCols =
        OfflineFirstCollectionsRepository(
      remote: remoteCols,
      database: db,
      userId: 'u1',
    );
    final OfflineFirstSearchRepository offlineSearch =
        OfflineFirstSearchRepository(
      remote: _FailingSearchRemote(),
      database: db,
      userId: 'u1',
    );
    final OfflineFirstDashboardRepository offlineDash =
        OfflineFirstDashboardRepository(
      remote: _FailingDashboardRemote(),
      database: db,
      userId: 'u1',
    );

    // 1. Online read populates local cache.
    final List<SavedItem> onlineItems = await offlineLib.fetchItems();
    expect(onlineItems.single.title, 'Dart Null Safety');

    // 2. Device goes offline: reads, search, and dashboard still work from Drift.
    remoteLib.isOffline = true;
    remoteCols.isOffline = true;

    final List<SavedItem> cachedItems = await offlineLib.fetchItems();
    expect(cachedItems.single.isOfflineAvailable, isTrue);

    final List<SearchResult> offlineMatches =
        await offlineSearch.search(const SearchQuery(text: 'Null Safety'));
    expect(offlineMatches.length, 1);

    final DashboardOverview offlineOverview = await offlineDash.fetchOverview();
    expect(offlineOverview.syncState, SyncConnectionState.offline);
    expect(offlineOverview.totalSavedCount, 1);

    // 3. Offline mutations queue into SyncOutbox without losing user edits.
    final SavedItem offlineEdited = await offlineLib.updateItem(
      'item-1',
      const SavedItemPatch(
        title: 'Edited Offline Title',
        category: 'Languages',
      ),
    );
    expect(offlineEdited.title, 'Edited Offline Title');
    expect(offlineEdited.editedFields, containsAll(<String>['title', 'category']));

    final UserCollection offlineCol =
        await offlineCols.createCollection(name: 'Offline Folder');
    expect(offlineCol.name, 'Offline Folder');
    expect(await db.countPendingOutbox('u1'), 2);

    // 4. Device reconnects -> SyncEngine flushes outbox and pulls clean state.
    remoteLib.isOffline = false;
    remoteCols.isOffline = false;

    final SyncEngine engine = SyncEngine(
      database: db,
      remoteLibrary: remoteLib,
      remoteCollections: remoteCols,
    );
    final SyncStatus syncStatus = await engine.syncNow('u1');

    expect(syncStatus.connectionState, SyncConnectionState.synced);
    expect(syncStatus.pendingOutboxCount, 0);
    expect(remoteLib.store['item-1']?.title, 'Edited Offline Title');
    expect(remoteCols.store.values.single.name, 'Offline Folder');
  });
}
