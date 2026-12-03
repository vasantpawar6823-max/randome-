import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/application/search_controller.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';

class _FakeSearchRepository implements SearchRepository {
  final List<SearchQuery> recordedQueries = <SearchQuery>[];
  List<SearchResult> resultsToReturn = <SearchResult>[];
  Exception? errorToThrow;

  @override
  Future<List<SearchResult>> search(SearchQuery query) async {
    recordedQueries.add(query);
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return resultsToReturn;
  }
}

void main() {
  group('SearchController', () {
    test('remains idle and honest when cloud is unconfigured', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final SearchController controller =
          container.read(searchControllerProvider.notifier);

      await controller.executeSearch('flutter');
      final SearchState keywordState = container.read(searchControllerProvider);
      expect(keywordState.results, isEmpty);
      expect(keywordState.hasSearched, isFalse);

      await controller.setMode(SearchMode.semantic);
      final SearchState semanticState = container.read(searchControllerProvider);
      expect(semanticState.mode, SearchMode.semantic);
      expect(semanticState.semanticUnavailableReason, contains('Phase 4'));
    });

    test('executes keyword search, filters by platform, surfaces errors, and clears', () async {
      final _FakeSearchRepository fakeRepo = _FakeSearchRepository();
      final SavedItem sampleItem = SavedItem(
        id: 'item-1',
        userId: 'user-1',
        sourceUrl: 'https://www.instagram.com/p/xyz',
        platform: SocialPlatform.instagram,
        title: 'Typography Grid System',
        savedAt: DateTime.utc(2026, 2, 1),
      );
      fakeRepo.resultsToReturn = <SearchResult>[
        SearchResult(
          item: sampleItem,
          mode: SearchMode.keyword,
          score: 0.95,
          matchedSnippet: 'Modular typography scale tips',
        ),
      ];

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          searchRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final SearchController controller =
          container.read(searchControllerProvider.notifier);

      await controller.executeSearch('typography');
      expect(fakeRepo.recordedQueries.last.text, 'typography');
      expect(fakeRepo.recordedQueries.last.mode, SearchMode.keyword);
      expect(container.read(searchControllerProvider).results.length, 1);

      await controller.selectPlatform(SocialPlatform.instagram);
      expect(
        fakeRepo.recordedQueries.last.platform,
        SocialPlatform.instagram,
      );

      fakeRepo.errorToThrow = const SearchFailureException('Database timeout');
      await controller.executeSearch();
      expect(
        container.read(searchControllerProvider).errorMessage,
        'Database timeout',
      );
      expect(container.read(searchControllerProvider).results, isEmpty);

      controller.clearSearch();
      expect(container.read(searchControllerProvider), const SearchState());
    });
  });
}
