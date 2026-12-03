import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';

void main() {
  group('SupabaseLibraryRepository when cloud is unconfigured', () {
    test('returns empty data on reads and throws LibraryConfigurationException on mutations', () async {
      const SupabaseLibraryRepository repository =
          SupabaseLibraryRepository(null);

      expect(repository.isConfigured, isFalse);
      expect(await repository.fetchItems(), isEmpty);
      expect(await repository.fetchItemById('item-1'), isNull);

      await expectLater(
        repository.updateItem(
          'item-1',
          const SavedItemPatch(title: 'Updated title'),
        ),
        throwsA(isA<LibraryConfigurationException>()),
      );

      await expectLater(
        repository.deleteItem('item-1'),
        throwsA(isA<LibraryConfigurationException>()),
      );
    });
  });

  group('SupabaseLibraryRepository row mapping and edited_fields handling', () {
    test('mapRow maps public.saved_items columns accurately', () {
      final SavedItem item = SupabaseLibraryRepository.mapRow(<String, dynamic>{
        'id': 'item-123',
        'user_id': 'user-456',
        'source_url': 'https://youtube.com/watch?v=xyz',
        'canonical_url': 'https://www.youtube.com/watch?v=xyz',
        'canonical_url_hash': 'hash-abc',
        'platform': 'youtube',
        'title': 'Pgvector Indexing Explained',
        'description': 'Deep dive into HNSW indexes',
        'author_name': 'Data Channel',
        'author_handle': '@datachannel',
        'thumbnail_url': 'https://img.youtube.com/vi/xyz/0.jpg',
        'category': 'Databases',
        'ai_category': 'Engineering',
        'ai_summary': 'Explains cosine similarity and HNSW parameters.',
        'hashtags': <dynamic>['pgvector', 'postgres'],
        'user_notes': 'Revisit section on ef_construction',
        'edited_fields': <String, dynamic>{
          'title': true,
          'category': true,
          'description': false,
        },
        'is_favorite': true,
        'is_archived': false,
        'saved_at': '2026-11-20T10:15:00.000Z',
        'updated_at': '2026-11-21T12:00:00.000Z',
      });

      expect(item.id, 'item-123');
      expect(item.userId, 'user-456');
      expect(item.sourceUrl, 'https://youtube.com/watch?v=xyz');
      expect(item.canonicalUrl, 'https://www.youtube.com/watch?v=xyz');
      expect(item.canonicalUrlHash, 'hash-abc');
      expect(item.platform, SocialPlatform.youtube);
      expect(item.title, 'Pgvector Indexing Explained');
      expect(item.description, 'Deep dive into HNSW indexes');
      expect(item.authorName, 'Data Channel');
      expect(item.authorHandle, '@datachannel');
      expect(item.thumbnailUrl, 'https://img.youtube.com/vi/xyz/0.jpg');
      expect(item.category, 'Databases');
      expect(item.aiCategory, 'Engineering');
      expect(item.aiSummary, 'Explains cosine similarity and HNSW parameters.');
      expect(item.hashtags, <String>['pgvector', 'postgres']);
      expect(item.userNotes, 'Revisit section on ef_construction');
      expect(item.editedFields, <String>{'title', 'category'});
      expect(item.isFavorite, isTrue);
      expect(item.isArchived, isFalse);
      expect(item.savedAt, DateTime.utc(2026, 11, 20, 10, 15));
      expect(item.updatedAt, DateTime.utc(2026, 11, 21, 12));
    });

    test('parseEditedFields handles array representation and nulls', () {
      expect(
        SupabaseLibraryRepository.parseEditedFields(
          <String>['title', 'user_notes'],
        ),
        <String>{'title', 'user_notes'},
      );
      expect(SupabaseLibraryRepository.parseEditedFields(null), isEmpty);
    });

    test('buildUpdatePayload preserves existing edited_fields and adds touched keys', () {
      final Map<String, dynamic> payload =
          SupabaseLibraryRepository.buildUpdatePayload(
        const SavedItemPatch(
          title: '  Refined Title  ',
          hashtags: <String>['#flutter', ' riverpod ', ''],
          clearCategory: true,
        ),
        existingEditedFields: const <String>{'user_notes', 'description'},
      );

      expect(payload['title'], 'Refined Title');
      expect(payload['hashtags'], <String>['flutter', 'riverpod']);
      expect(payload.containsKey('category'), isTrue);
      expect(payload['category'], isNull);
      expect(
        payload['edited_fields'],
        <String, bool>{
          'category': true,
          'description': true,
          'hashtags': true,
          'title': true,
          'user_notes': true,
        },
      );
    });

    test('buildUpdatePayload omits edited_fields for non-metadata toggles', () {
      final Map<String, dynamic> payload =
          SupabaseLibraryRepository.buildUpdatePayload(
        const SavedItemPatch(isFavorite: true, isArchived: false),
        existingEditedFields: const <String>{'title'},
      );

      expect(payload['is_favorite'], isTrue);
      expect(payload['is_archived'], isFalse);
      expect(payload.containsKey('edited_fields'), isFalse);
    });

    test('buildUpdatePayload honors editedFieldsOverride when provided', () {
      final Map<String, dynamic> payload =
          SupabaseLibraryRepository.buildUpdatePayload(
        const SavedItemPatch(
          title: 'Reset',
          editedFieldsOverride: <String>{'title'},
        ),
        existingEditedFields: const <String>{'description', 'category'},
      );

      expect(payload['edited_fields'], <String, bool>{'title': true});
    });
  });
}
