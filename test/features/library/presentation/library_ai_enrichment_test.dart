import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/ai_enrichment_repository.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/library/presentation/widgets/library_item_detail_sheet.dart';

class _FakeLibraryRepo implements LibraryRepository {
  _FakeLibraryRepo(this.item);
  final SavedItem item;

  @override
  Future<void> deleteItem(String id) async {}

  @override
  Future<SavedItem?> fetchItemById(String id) async => item;

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async =>
      <SavedItem>[item];

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async => item;
}

class _FakeAiRepo implements AiEnrichmentRepository {
  @override
  Future<AiEnrichmentOutcome> enrichItem(String itemId) async {
    return AiEnrichmentOutcome(
      preservedUserFields: const <String>['category'],
      item: SavedItem(
        id: itemId,
        userId: 'user-1',
        sourceUrl: 'https://example.com/post',
        platform: SocialPlatform.website,
        title: 'Clean Flutter Guide',
        category: 'My Custom Category',
        aiCategory: 'Software Development',
        aiSummary: 'Concise AI summary about Flutter.',
        hashtags: const <String>['flutter', 'architecture'],
        editedFields: const <String>{'category'},
        savedAt: DateTime.utc(2026, 12, 3),
      ),
    );
  }
}

void main() {
  testWidgets('Enrich with AI updates summary/tags while preserving edited category', (
    WidgetTester tester,
  ) async {
    final SavedItem initial = SavedItem(
      id: 'item-1',
      userId: 'user-1',
      sourceUrl: 'https://example.com/post',
      platform: SocialPlatform.website,
      title: 'Clean Flutter Guide',
      category: 'My Custom Category',
      editedFields: const <String>{'category'},
      savedAt: DateTime.utc(2026, 12, 3),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_FakeLibraryRepo(initial)),
          aiEnrichmentRepositoryProvider.overrideWithValue(_FakeAiRepo()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: LibraryItemDetailSheet(item: initial),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enrich with AI'));
    await tester.pumpAndSettle();

    expect(find.text('Concise AI summary about Flutter.'), findsOneWidget);
    expect(
      find.text('AI updated (preserved edits: category).'),
      findsOneWidget,
    );
    expect(find.text('My Custom Category'), findsOneWidget);
    expect(find.text('flutter, architecture'), findsOneWidget);
  });
}
