import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';

void main() {
  group('SupabaseSearchRepository when unconfigured', () {
    const SupabaseSearchRepository repository = SupabaseSearchRepository(null);

    test('reports unconfigured and refuses to fabricate search results', () async {
      expect(repository.isCloudConfigured, isFalse);
      expect(repository.isSemanticConfigured, isFalse);

      await expectLater(
        repository.search(const SearchQuery(text: 'flutter')),
        throwsA(isA<SearchConfigurationException>()),
      );

      await expectLater(
        repository.search(
          const SearchQuery(
            text: 'design systems',
            mode: SearchMode.semantic,
          ),
        ),
        throwsA(
          isA<SemanticSearchUnavailableException>().having(
            (SemanticSearchUnavailableException e) => e.message,
            'message',
            allOf(contains('Phase 4'), contains('pgvector')),
          ),
        ),
      );
    });
  });

  group('SupabaseSearchRepository helpers', () {
    test('mapSavedItemRow and buildMatchedSnippet handle real row fields', () {
      final SavedItem item =
          SupabaseSearchRepository.mapSavedItemRow(<String, dynamic>{
        'id': 'item-42',
        'user_id': 'user-1',
        'source_url': 'https://x.com/example/status/1',
        'platform': 'x',
        'title': 'PostgreSQL Indexing Tips',
        'description': 'Using GIN indexes for tsvector full-text search',
        'ai_summary': 'Covers GIN vs GiST trade-offs in PostgreSQL.',
        'hashtags': <String>['postgres', 'search'],
        'edited_fields': <String, dynamic>{'title': true},
        'saved_at': '2026-02-10T14:00:00.000Z',
      });

      expect(item.platform, SocialPlatform.x);
      expect(item.title, 'PostgreSQL Indexing Tips');
      expect(item.editedFields, <String>{'title'});

      final String? snippet = SupabaseSearchRepository.buildMatchedSnippet(
        item,
        'tsvector',
      );
      expect(snippet, 'Using GIN indexes for tsvector full-text search');
    });
  });
}
