import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/library/presentation/screens/library_screen.dart';
import 'package:savebox/features/library/presentation/widgets/library_item_detail_sheet.dart';

class _FakeLibraryRepository implements LibraryRepository {
  _FakeLibraryRepository(List<SavedItem> initialItems)
      : _items = List<SavedItem>.of(initialItems);

  final List<SavedItem> _items;
  final List<SavedItemPatch> recordedPatches = <SavedItemPatch>[];
  final List<String> deletedIds = <String>[];

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    Iterable<SavedItem> filtered = _items;
    if (query.platform != null) {
      filtered = filtered.where((SavedItem i) => i.platform == query.platform);
    }
    if (query.category != null) {
      filtered = filtered.where((SavedItem i) => i.category == query.category);
    }
    if (query.favoritesOnly) {
      filtered = filtered.where((SavedItem i) => i.isFavorite);
    }
    if (!query.includeArchived) {
      filtered = filtered.where((SavedItem i) => !i.isArchived);
    }

    final List<SavedItem> result = filtered.toList();
    switch (query.sortOrder) {
      case LibrarySortOrder.newestFirst:
        result.sort((SavedItem a, SavedItem b) => b.savedAt.compareTo(a.savedAt));
      case LibrarySortOrder.oldestFirst:
        result.sort((SavedItem a, SavedItem b) => a.savedAt.compareTo(b.savedAt));
      case LibrarySortOrder.titleAscending:
        result.sort(
          (SavedItem a, SavedItem b) =>
              a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }
    return result;
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async {
    for (final SavedItem item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    recordedPatches.add(patch);
    final int index = _items.indexWhere((SavedItem item) => item.id == id);
    if (index == -1) {
      throw StateError('Item not found');
    }
    final SavedItem existing = _items[index];
    final SavedItem updated = existing.copyWith(
      title: patch.title ?? existing.title,
      description:
          patch.clearDescription ? null : (patch.description ?? existing.description),
      category: patch.clearCategory ? null : (patch.category ?? existing.category),
      hashtags: patch.hashtags ?? existing.hashtags,
      userNotes:
          patch.clearUserNotes ? null : (patch.userNotes ?? existing.userNotes),
      isFavorite: patch.isFavorite ?? existing.isFavorite,
      isArchived: patch.isArchived ?? existing.isArchived,
      editedFields: <String>{
        ...existing.editedFields,
        ...patch.touchedMetadataFields,
      },
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteItem(String id) async {
    deletedIds.add(id);
    _items.removeWhere((SavedItem item) => item.id == id);
  }
}

List<SavedItem> _testItems() => <SavedItem>[
      SavedItem(
        id: '1',
        userId: 'u1',
        sourceUrl: 'https://youtube.com/watch?v=alpha',
        platform: SocialPlatform.youtube,
        title: 'Zebra Video Guide',
        description: 'Detailed walkthrough',
        category: 'Engineering',
        hashtags: const <String>['flutter', 'dart'],
        userNotes: 'Check chapter 2',
        isFavorite: true,
        savedAt: DateTime.utc(2026, 11, 2),
      ),
      SavedItem(
        id: '2',
        userId: 'u1',
        sourceUrl: 'https://instagram.com/p/beta',
        platform: SocialPlatform.instagram,
        title: 'Alpha Design System',
        description: 'Typography grid reference',
        category: 'Design',
        hashtags: const <String>['ui'],
        isFavorite: false,
        savedAt: DateTime.utc(2026, 11, 5),
      ),
    ];

Widget _buildTestApp({
  required bool cloudConfigured,
  required LibraryRepository repository,
  LibraryUrlLauncher? onLaunchUrl,
}) {
  return ProviderScope(
    overrides: [
      cloudConfiguredProvider.overrideWithValue(cloudConfigured),
      libraryRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: LibraryScreen(onLaunchUrl: onLaunchUrl),
    ),
  );
}

class _SignedOutAuthSessionNotifier extends AuthSessionNotifier {
  @override
  AuthSessionState build() => const AuthSessionState.unauthenticated();
}

void main() {
  testWidgets('shows honest unconfigured cloud state when cloud is not configured', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        cloudConfigured: false,
        repository: _FakeLibraryRepository(const <SavedItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud library not configured'), findsOneWidget);
    expect(find.textContaining('SAVEBOX_SUPABASE_URL'), findsOneWidget);
  });

  testWidgets('shows sign-in prompt when cloud is configured but user is signed out', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          authSessionStateProvider.overrideWith(_SignedOutAuthSessionNotifier.new),
          libraryRepositoryProvider.overrideWithValue(
            _FakeLibraryRepository(const <SavedItem>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LibraryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in to view your library'), findsOneWidget);
    expect(find.text('Your library is empty'), findsNothing);
  });

  testWidgets('shows empty library state when cloud is configured but empty', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        cloudConfigured: true,
        repository: _FakeLibraryRepository(const <SavedItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your library is empty'), findsOneWidget);
  });

  testWidgets('filters by platform, category, favorite and sorts items', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        cloudConfigured: true,
        repository: _FakeLibraryRepository(_testItems()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zebra Video Guide'), findsOneWidget);
    expect(find.text('Alpha Design System'), findsOneWidget);

    // Filter by Favorites chip
    await tester.tap(find.widgetWithText(FilterChip, 'Favorites'));
    await tester.pumpAndSettle();

    expect(find.text('Zebra Video Guide'), findsOneWidget);
    expect(find.text('Alpha Design System'), findsNothing);

    // Clear filters
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Design System'), findsOneWidget);

    // Filter by Category chip
    await tester.tap(find.widgetWithText(ChoiceChip, 'Design'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Design System'), findsOneWidget);
    expect(find.text('Zebra Video Guide'), findsNothing);

    // Filter by YouTube platform too -> empty matching state
    await tester.tap(find.widgetWithText(ChoiceChip, 'YouTube'));
    await tester.pumpAndSettle();
    expect(find.text('No matching items'), findsOneWidget);

    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Zebra Video Guide'), findsOneWidget);
    expect(find.text('Alpha Design System'), findsOneWidget);

    // Sort by Title (A-Z)
    await tester.tap(find.byTooltip('Sort library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title (A–Z)'));
    await tester.pumpAndSettle();

    final Offset alphaPos = tester.getTopLeft(find.text('Alpha Design System'));
    final Offset zebraPos = tester.getTopLeft(find.text('Zebra Video Guide'));
    expect(alphaPos.dy, lessThan(zebraPos.dy));
  });

  testWidgets('opens detail editor sheet, launches URL, saves metadata edits, and deletes item', (
    WidgetTester tester,
  ) async {
    final _FakeLibraryRepository repository =
        _FakeLibraryRepository(_testItems());
    Uri? launchedUri;

    await tester.pumpWidget(
      _buildTestApp(
        cloudConfigured: true,
        repository: repository,
        onLaunchUrl: (Uri uri) async {
          launchedUri = uri;
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    // Open detail sheet for Alpha Design System
    await tester.tap(find.text('Alpha Design System'));
    await tester.pumpAndSettle();

    expect(find.text('Open Link'), findsOneWidget);
    await tester.tap(find.text('Open Link'));
    await tester.pumpAndSettle();
    expect(launchedUri, Uri.parse('https://instagram.com/p/beta'));

    // Edit title, category, hashtags, notes
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'Alpha Design Edited',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Hashtags'),
      'ui, layout',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Personal Notes'),
      'Updated note',
    );

    await tester.ensureVisible(find.text('Save Changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha Design Edited'), findsOneWidget);
    expect(repository.recordedPatches, hasLength(1));
    expect(repository.recordedPatches.first.title, 'Alpha Design Edited');
    expect(repository.recordedPatches.first.hashtags, <String>['ui', 'layout']);
    expect(repository.recordedPatches.first.userNotes, 'Updated note');

    // Reopen and delete item
    await tester.tap(find.text('Alpha Design Edited'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete saved item?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(repository.deletedIds, <String>['2']);
    expect(find.text('Alpha Design Edited'), findsNothing);
  });

  testWidgets('handles narrow phone viewport and 1.4x text scale without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _buildTestApp(
        cloudConfigured: true,
        repository: _FakeLibraryRepository(<SavedItem>[
          SavedItem(
            id: 'long-1',
            userId: 'u1',
            sourceUrl: 'https://youtube.com/watch?v=long',
            platform: SocialPlatform.youtube,
            title: 'Zebra Video Guide',
            authorHandle: '@very_long_creator_handle_that_would_overflow_row',
            editedFields: const <String>{'title'},
            savedAt: DateTime.utc(2026, 11, 2),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zebra Video Guide'), findsOneWidget);
    await tester.tap(find.text('Zebra Video Guide'));
    await tester.pumpAndSettle();

    expect(find.text('Save Changes'), findsOneWidget);
  });
}
