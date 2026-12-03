import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/collections/data/repositories/supabase_collections_repository.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

void main() {
  group('SupabaseCollectionsRepository when cloud is unconfigured', () {
    const SupabaseCollectionsRepository repository =
        SupabaseCollectionsRepository(null);

    test('reads return empty without mock fallback and mutations fail honestly', () async {
      expect(repository.isConfigured, isFalse);
      expect(await repository.fetchCollections(), isEmpty);
      expect(await repository.fetchCollectionById('col-1'), isNull);
      expect(await repository.fetchItemCollectionIds('item-1'), isEmpty);
      expect(await repository.fetchCollectionItems('col-1'), isEmpty);

      await expectLater(
        repository.createCollection(name: 'Design'),
        throwsA(isA<CollectionsConfigurationException>()),
      );
      await expectLater(
        repository.updateCollection(id: 'col-1', name: 'Renamed'),
        throwsA(isA<CollectionsConfigurationException>()),
      );
      await expectLater(
        repository.deleteCollection('col-1'),
        throwsA(isA<CollectionsConfigurationException>()),
      );
      await expectLater(
        repository.addItemToCollection(
          collectionId: 'col-1',
          itemId: 'item-1',
        ),
        throwsA(isA<CollectionsConfigurationException>()),
      );
      await expectLater(
        repository.removeItemFromCollection(
          collectionId: 'col-1',
          itemId: 'item-1',
        ),
        throwsA(isA<CollectionsConfigurationException>()),
      );
    });
  });

  group('SupabaseCollectionsRepository row mappers', () {
    test('mapCollectionRow parses PostgREST aggregate item count and metadata', () {
      final UserCollection collection =
          SupabaseCollectionsRepository.mapCollectionRow(<String, dynamic>{
        'id': 'col-123',
        'user_id': 'user-1',
        'name': 'UI Inspiration',
        'description': 'Component libraries and motion refs',
        'icon_name': 'palette',
        'color_hex': '#3B5BDB',
        'collection_items': <Map<String, dynamic>>[
          <String, dynamic>{'count': 7},
        ],
        'created_at': '2026-01-10T10:00:00.000Z',
        'updated_at': '2026-01-12T12:30:00.000Z',
      });

      expect(collection.id, 'col-123');
      expect(collection.userId, 'user-1');
      expect(collection.name, 'UI Inspiration');
      expect(collection.description, 'Component libraries and motion refs');
      expect(collection.iconName, 'palette');
      expect(collection.colorHex, '#3B5BDB');
      expect(collection.itemCount, 7);
      expect(collection.createdAt.isUtc, isTrue);
      expect(collection.updatedAt, isNotNull);
    });

    test('mapSavedItemRow maps edited_fields jsonb and hashtags accurately', () {
      final SavedItem item =
          SupabaseCollectionsRepository.mapSavedItemRow(<String, dynamic>{
        'id': 'item-1',
        'user_id': 'user-1',
        'source_url': 'https://youtube.com/watch?v=abc',
        'platform': 'youtube',
        'title': 'Riverpod 3 Deep Dive',
        'category': 'Development',
        'hashtags': <String>['flutter', 'riverpod'],
        'edited_fields': <String, dynamic>{
          'title': true,
          'category': true,
          'description': false,
        },
        'is_favorite': true,
        'saved_at': '2026-02-01T08:00:00.000Z',
      });

      expect(item.id, 'item-1');
      expect(item.platform, SocialPlatform.youtube);
      expect(item.title, 'Riverpod 3 Deep Dive');
      expect(item.hashtags, <String>['flutter', 'riverpod']);
      expect(item.editedFields, <String>{'title', 'category'});
      expect(item.isFavorite, isTrue);
    });
  });
}
