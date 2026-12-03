import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

class _FakeCollectionsRepository implements CollectionsRepository {
  _FakeCollectionsRepository(List<UserCollection> initial)
      : _collections = List<UserCollection>.from(initial);

  final List<UserCollection> _collections;
  int _counter = 1;
  final List<(String collectionId, String itemId)> removedPairs =
      <(String, String)>[];

  @override
  Future<List<UserCollection>> fetchCollections() async =>
      List<UserCollection>.unmodifiable(_collections);

  @override
  Future<UserCollection?> fetchCollectionById(String id) async {
    for (final UserCollection collection in _collections) {
      if (collection.id == id) {
        return collection;
      }
    }
    return null;
  }

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final UserCollection created = UserCollection(
      id: 'col-${_counter++}',
      userId: 'user-1',
      name: name,
      description: description,
      iconName: iconName,
      colorHex: colorHex,
      createdAt: DateTime.utc(2026, 2, 1),
    );
    _collections.add(created);
    return created;
  }

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final int index = _collections.indexWhere((UserCollection c) => c.id == id);
    final UserCollection current = _collections[index];
    final UserCollection updated = UserCollection(
      id: current.id,
      userId: current.userId,
      name: name ?? current.name,
      description: description == '' ? null : (description ?? current.description),
      iconName: iconName ?? current.iconName,
      colorHex: colorHex ?? current.colorHex,
      itemCount: current.itemCount,
      createdAt: current.createdAt,
      updatedAt: DateTime.utc(2026, 2, 2),
    );
    _collections[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteCollection(String id) async {
    _collections.removeWhere((UserCollection c) => c.id == id);
  }

  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) async {}

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {
    removedPairs.add((collectionId, itemId));
  }

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async =>
      const <String>[];
}

void main() {
  group('CollectionsController', () {
    test('returns empty list when cloud is unconfigured', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final List<UserCollection> result =
          await container.read(collectionsControllerProvider.future);
      expect(result, isEmpty);
    });

    test('supports create, rename, remove item, and delete collection', () async {
      final _FakeCollectionsRepository fakeRepo = _FakeCollectionsRepository(
        <UserCollection>[
          UserCollection(
            id: 'col-existing',
            userId: 'user-1',
            name: 'Zebra Refs',
            itemCount: 2,
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        ],
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          collectionsRepositoryProvider.overrideWithValue(fakeRepo),
          collectionItemsFetcherProvider.overrideWithValue(
            (String collectionId) async => <SavedItem>[
              SavedItem(
                id: 'item-1',
                userId: 'user-1',
                sourceUrl: 'https://example.com',
                platform: SocialPlatform.website,
                title: 'Example',
                savedAt: DateTime.utc(2026, 1, 2),
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      final List<UserCollection> initial =
          await container.read(collectionsControllerProvider.future);
      expect(initial.map((UserCollection c) => c.name), <String>['Zebra Refs']);

      final CollectionsController controller =
          container.read(collectionsControllerProvider.notifier);

      await controller.createCollection(
        name: 'Architecture',
        description: 'System diagrams',
      );
      expect(
        container.read(collectionsControllerProvider).asData?.value.map(
              (UserCollection c) => c.name,
            ),
        <String>['Architecture', 'Zebra Refs'],
      );

      await controller.updateCollection(
        id: 'col-existing',
        name: 'Design Systems',
      );
      expect(
        container.read(collectionsControllerProvider).asData?.value.map(
              (UserCollection c) => c.name,
            ),
        <String>['Architecture', 'Design Systems'],
      );

      await controller.removeItemFromCollection(
        collectionId: 'col-existing',
        itemId: 'item-1',
      );
      expect(fakeRepo.removedPairs, <(String, String)>[('col-existing', 'item-1')]);
      final UserCollection updatedExisting = container
          .read(collectionsControllerProvider)
          .asData!
          .value
          .firstWhere((UserCollection c) => c.id == 'col-existing');
      expect(updatedExisting.itemCount, 1);

      await controller.deleteCollection('col-existing');
      expect(
        container.read(collectionsControllerProvider).asData?.value.length,
        1,
      );
    });
  });
}
