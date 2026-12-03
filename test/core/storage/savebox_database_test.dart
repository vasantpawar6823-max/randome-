import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';

void main() {
  late SaveboxDatabase db;

  setUp(() {
    db = SaveboxDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('caches remote items, preserves dirty rows, and supports offline queries', () async {
    final SavedItem first = SavedItem(
      id: 'item-1',
      userId: 'u1',
      sourceUrl: 'https://youtube.com/watch?v=1',
      platform: SocialPlatform.youtube,
      title: 'Drift Offline Persistence',
      category: 'Engineering',
      hashtags: const <String>['flutter', 'sqlite'],
      userNotes: 'Great tutorial',
      savedAt: DateTime.utc(2026, 12, 1),
    );
    final SavedItem second = SavedItem(
      id: 'item-2',
      userId: 'u1',
      sourceUrl: 'https://instagram.com/p/2',
      platform: SocialPlatform.instagram,
      title: 'Minimalist Typography',
      category: 'Design',
      isFavorite: true,
      savedAt: DateTime.utc(2026, 12, 2),
    );

    await db.cacheRemoteItems('u1', <SavedItem>[first, second]);
    expect(await db.countCachedItems('u1'), 2);

    // Mark item-1 dirty with local user edits.
    await db.upsertLocalItem(
      first.copyWith(
        title: 'My Edited Offline Title',
        editedFields: const <String>{'title'},
      ),
      syncDirty: true,
    );

    // Remote pull attempts to overwrite item-1 and removes item-2.
    await db.cacheRemoteItems(
      'u1',
      <SavedItem>[first.copyWith(title: 'Stale Remote Title')],
      pruneMissing: true,
    );

    final SavedItem? loaded1 = await db.fetchLocalItemById('u1', 'item-1');
    expect(loaded1?.title, 'My Edited Offline Title');
    expect(loaded1?.editedFields, const <String>{'title'});
    expect(await db.fetchLocalItemById('u1', 'item-2'), isNull);

    final List<SavedItem> searchHits = await db.searchLocalItems('u1', 'edited title');
    expect(searchHits.length, 1);
    expect(searchHits.first.id, 'item-1');

    final List<SavedItem> ytOnly = await db.fetchLocalItems(
      'u1',
      query: const LibraryQuery(platform: SocialPlatform.youtube),
    );
    expect(ytOnly.length, 1);
  });

  test('tracks collections, memberships, outbox FIFO, and sync cursors', () async {
    final UserCollection col = UserCollection(
      id: 'col-1',
      userId: 'u1',
      name: 'Reading List',
      createdAt: DateTime.utc(2026, 12, 1),
    );
    await db.upsertLocalCollection(col);
    await db.upsertLocalItem(
      SavedItem(
        id: 'item-1',
        userId: 'u1',
        sourceUrl: 'https://example.com',
        platform: SocialPlatform.website,
        title: 'Offline First Guide',
        savedAt: DateTime.utc(2026, 12, 1),
      ),
    );
    await db.setLocalCollectionMembership(
      userId: 'u1',
      collectionId: 'col-1',
      itemId: 'item-1',
      present: true,
    );

    final List<UserCollection> cols = await db.fetchLocalCollections('u1');
    expect(cols.single.itemCount, 1);
    expect(await db.fetchLocalItemCollectionIds('u1', 'item-1'), <String>{'col-1'});

    final int outboxId = await db.enqueueOutbox(
      userId: 'u1',
      entityType: 'saved_item',
      entityId: 'item-1',
      operation: 'update',
      payload: const <String, dynamic>{'title': 'Updated'},
    );
    expect(await db.countPendingOutbox('u1'), 1);

    await db.completeOutboxEntry(outboxId);
    expect(await db.countPendingOutbox('u1'), 0);

    final DateTime syncedAt = DateTime.utc(2026, 12, 3, 12);
    await db.saveSyncCursor(scope: 'user:u1', lastSyncedAt: syncedAt);
    final SyncCursor? cursor = await db.getSyncCursor('user:u1');
    expect(cursor?.lastSyncedAt?.toUtc(), syncedAt);
  });
}
