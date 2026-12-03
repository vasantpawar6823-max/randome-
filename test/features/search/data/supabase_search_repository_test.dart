import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';

void main() {
  group('SupabaseSearchRepository when unconfigured', () {
    final SupabaseSearchRepository repository = SupabaseSearchRepository(null);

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

  group('SupabaseSearchRepository semantic backend integration', () {
    test('posts semantic query to FastAPI and parses ranked results', () async {
      late Uri capturedUri;
      late Map<String, dynamic> capturedBody;

      final MockClient mockHttp = MockClient((http.Request request) async {
        capturedUri = request.url;
        capturedBody =
            jsonDecode(request.body) as Map<String, dynamic>;
        expect(request.headers['Authorization'], 'Bearer jwt-abc');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'mode': 'semantic',
            'results': <Map<String, dynamic>>[
              <String, dynamic>{
                'score': 0.91,
                'matched_snippet': 'Vector similarity guide',
                'item': <String, dynamic>{
                  'id': 'item-99',
                  'user_id': 'user-1',
                  'source_url': 'https://example.com/vector',
                  'platform': 'website',
                  'title': 'pgvector HNSW Indexing',
                  'ai_category': 'Databases',
                  'ai_summary': 'Vector similarity guide',
                  'hashtags': <String>['pgvector'],
                  'saved_at': '2026-12-03T10:00:00Z',
                },
              },
            ],
          }),
          200,
        );
      });

      final SupabaseSearchRepository repo = SupabaseSearchRepository(
        null,
        apiBaseUrl: 'https://api.savebox.test/',
        httpClient: mockHttp,
        accessTokenProvider: () => 'jwt-abc',
      );

      final List<SearchResult> results = await repo.search(
        const SearchQuery(
          text: 'semantic similarity search',
          mode: SearchMode.semantic,
          platform: SocialPlatform.website,
          limit: 15,
        ),
      );

      expect(capturedUri.toString(), 'https://api.savebox.test/api/v1/search');
      expect(capturedBody['mode'], 'semantic');
      expect(capturedBody['platform'], 'website');
      expect(results.length, 1);
      expect(results.first.item.id, 'item-99');
      expect(results.first.score, 0.91);
    });

    test('surfaces SemanticSearchUnavailableException on HTTP 503', () async {
      final MockClient mockHttp = MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'detail': 'Semantic search requires GEMINI_API_KEY on backend.',
          }),
          503,
        );
      });

      final SupabaseSearchRepository repo = SupabaseSearchRepository(
        null,
        apiBaseUrl: 'https://api.savebox.test',
        httpClient: mockHttp,
        accessTokenProvider: () => 'jwt-abc',
      );

      await expectLater(
        repo.search(
          const SearchQuery(text: 'ai search', mode: SearchMode.semantic),
        ),
        throwsA(
          isA<SemanticSearchUnavailableException>().having(
            (SemanticSearchUnavailableException e) => e.message,
            'message',
            contains('GEMINI_API_KEY'),
          ),
        ),
      );
    });
  });
}
