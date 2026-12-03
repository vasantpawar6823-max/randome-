import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/application/search_controller.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';
import 'package:savebox/features/search/presentation/screens/search_screen.dart';

class _WidgetFakeSearchRepository implements SearchRepository {
  bool failNext = false;
  final List<SearchQuery> queries = <SearchQuery>[];

  final List<SearchResult> _items = <SearchResult>[
    SearchResult(
      item: SavedItem(
        id: 'item-1',
        userId: 'user-1',
        sourceUrl: 'https://www.youtube.com/watch?v=search1',
        platform: SocialPlatform.youtube,
        title: 'PostgreSQL Full-Text Search Guide',
        category: 'Database',
        hashtags: const <String>['postgres', 'fts'],
        savedAt: DateTime.utc(2026, 2, 1),
      ),
      mode: SearchMode.keyword,
      score: 1.0,
      matchedSnippet: 'Weighted tsvector search across titles and notes',
    ),
  ];

  @override
  Future<List<SearchResult>> search(SearchQuery query) async {
    queries.add(query);
    if (failNext) {
      throw const SearchFailureException('Network error while searching');
    }
    return _items.where((SearchResult result) {
      final bool matchesPlatform =
          query.platform == null || result.item.platform == query.platform;
      final bool matchesText = query.text.trim().isEmpty ||
          result.item.title.toLowerCase().contains(query.text.toLowerCase());
      return matchesPlatform && matchesText;
    }).toList();
  }
}

void main() {
  testWidgets('shows honest unconfigured cloud and Phase 4 semantic dependency messages', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SearchScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud search is not configured'), findsOneWidget);

    await tester.tap(find.text('Semantic (AI)'));
    await tester.pumpAndSettle();

    expect(find.text('Semantic search requires Phase 4 backend'), findsOneWidget);
    expect(find.text('Switch to Keyword Search'), findsOneWidget);

    await tester.tap(find.text('Switch to Keyword Search'));
    await tester.pumpAndSettle();

    expect(find.text('Cloud search is not configured'), findsOneWidget);
  });

  testWidgets('supports keyword search, platform chips, empty state, and error state', (
    WidgetTester tester,
  ) async {
    final _WidgetFakeSearchRepository fakeRepo = _WidgetFakeSearchRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          searchRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SearchScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search your saved vault'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'PostgreSQL');
    await tester.tap(find.byTooltip('Run search'));
    await tester.pumpAndSettle();

    expect(find.text('PostgreSQL Full-Text Search Guide'), findsOneWidget);
    expect(
      find.text('Weighted tsvector search across titles and notes'),
      findsOneWidget,
    );

    // Filter by a platform with no matches -> empty state.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Instagram'));
    await tester.pumpAndSettle();
    expect(find.text('No matching items found'), findsOneWidget);

    // Clear filters -> returns to idle prompt.
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Search your saved vault'), findsOneWidget);

    // Error state on failed search.
    fakeRepo.failNext = true;
    await tester.enterText(find.byType(TextField), 'PostgreSQL');
    await tester.tap(find.byTooltip('Run search'));
    await tester.pumpAndSettle();

    expect(find.text('Search failed'), findsOneWidget);
    expect(find.text('Network error while searching'), findsOneWidget);
  });
}
