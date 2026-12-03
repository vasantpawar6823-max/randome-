import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:savebox/app.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/dashboard/presentation/screens/home_dashboard_screen.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/library/presentation/screens/library_screen.dart';
import 'package:savebox/features/saving/application/saving_controller.dart';
import 'package:savebox/features/saving/application/share_intent_coordinator.dart';
import 'package:savebox/features/saving/data/repositories/fastapi_saving_repository.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/repositories/saving_repository.dart';
import 'package:savebox/features/saving/presentation/widgets/quick_save_sheet.dart';

class _FakeSavingRepository implements SavingRepository {
  _FakeSavingRepository({this.isDuplicate = false, this.errorMessage});

  bool isDuplicate;
  String? errorMessage;
  String? lastSharedText;
  String? lastCollectionId;
  String? lastUserNotes;

  @override
  Future<SaveIngestResult> ingestUrl({
    required String sharedText,
    String? collectionId,
    String? userNotes,
  }) async {
    lastSharedText = sharedText;
    lastCollectionId = collectionId;
    lastUserNotes = userNotes;
    if (errorMessage != null) {
      throw SavingFailureException(errorMessage!);
    }
    return SaveIngestResult(
      item: SavedItem(
        id: 'item-1',
        userId: 'user-1',
        sourceUrl: sharedText,
        platform: SocialPlatform.youtube,
        title: 'Riverpod State Management',
        savedAt: DateTime.utc(2026, 12, 3),
      ),
      isDuplicate: isDuplicate,
      extractionStatus: isDuplicate ? 'duplicate' : 'complete',
    );
  }
}

class _FakeCollectionsRepository implements CollectionsRepository {
  _FakeCollectionsRepository(this.collections);

  final List<UserCollection> collections;

  @override
  Future<List<UserCollection>> fetchCollections() async => collections;

  @override
  Future<UserCollection?> fetchCollectionById(String id) async {
    for (final UserCollection collection in collections) {
      if (collection.id == id) return collection;
    }
    return null;
  }

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) =>
      throw UnimplementedError();

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCollection(String id) => throw UnimplementedError();

  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async =>
      const <String>[];
}

class _EmptyLibraryRepository implements LibraryRepository {
  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async =>
      const <SavedItem>[];

  @override
  Future<SavedItem?> fetchItemById(String id) async => null;

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) =>
      throw UnimplementedError();

  @override
  Future<void> deleteItem(String id) => throw UnimplementedError();
}

class _TestShareIntentSource implements ShareIntentSource {
  _TestShareIntentSource(this.initialMedia);

  final List<SharedMediaFile> initialMedia;
  final StreamController<List<SharedMediaFile>> _controller =
      StreamController<List<SharedMediaFile>>.broadcast();

  @override
  Future<List<SharedMediaFile>> getInitialMedia() async => initialMedia;

  @override
  Stream<List<SharedMediaFile>> getMediaStream() => _controller.stream;

  @override
  Future<void> reset() async {}

  Future<void> dispose() => _controller.close();
}

void main() {
  testWidgets('shows honest unconfigured-backend banner when apiBaseUrl is empty', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiBaseUrlProvider.overrideWithValue(''),
          collectionsRepositoryProvider.overrideWithValue(
            _FakeCollectionsRepository(const <UserCollection>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: QuickSaveSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backend saving engine not configured'), findsOneWidget);
    expect(find.textContaining('SAVEBOX_API_BASE_URL'), findsOneWidget);
    expect(find.text('Collection (optional)'), findsNothing);
  });

  testWidgets('updates live PlatformBadge preview as user types and validates URLs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiBaseUrlProvider.overrideWithValue('https://api.savebox.test'),
          collectionsRepositoryProvider.overrideWithValue(
            _FakeCollectionsRepository(const <UserCollection>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: QuickSaveSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlatformBadge), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'URL or shared text'),
      'Check out https://youtu.be/dQw4w9WgXcQ?si=tracking',
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlatformBadge), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(
      find.text('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'URL or shared text'),
      'https://twitter.com/flutterdev/status/123?s=20',
    );
    await tester.pumpAndSettle();

    expect(find.text('X'), findsOneWidget);
    expect(find.text('https://x.com/flutterdev/status/123'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'URL or shared text'),
      'not a url',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(find.text('No valid HTTP or HTTPS URL found.'), findsOneWidget);
  });

  testWidgets('submits URL, optional collection, and notes, and closes on new save', (
    WidgetTester tester,
  ) async {
    final _FakeSavingRepository savingRepo = _FakeSavingRepository();
    final List<UserCollection> collections = <UserCollection>[
      UserCollection(
        id: 'col-1',
        userId: 'user-1',
        name: 'Flutter Architecture',
        createdAt: DateTime.utc(2026, 11, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          apiBaseUrlProvider.overrideWithValue('https://api.savebox.test'),
          savingRepositoryProvider.overrideWithValue(savingRepo),
          collectionsRepositoryProvider.overrideWithValue(
            _FakeCollectionsRepository(collections),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Center(
                child: FilledButton(
                  onPressed: () => QuickSaveSheet.show(context),
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'URL or shared text'),
      'https://youtube.com/watch?v=abc123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notes (optional)'),
      'Key patterns around 12:30',
    );

    // Select collection from optional dropdown.
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flutter Architecture').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(savingRepo.lastSharedText, 'https://youtube.com/watch?v=abc123');
    expect(savingRepo.lastCollectionId, 'col-1');
    expect(savingRepo.lastUserNotes, 'Key patterns around 12:30');
    expect(find.byType(QuickSaveSheet), findsNothing);
    expect(
      find.text('Saved "Riverpod State Management" to your vault.'),
      findsOneWidget,
    );
  });

  testWidgets('displays duplicate-save feedback when item already exists', (
    WidgetTester tester,
  ) async {
    final _FakeSavingRepository savingRepo =
        _FakeSavingRepository(isDuplicate: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiBaseUrlProvider.overrideWithValue('https://api.savebox.test'),
          savingRepositoryProvider.overrideWithValue(savingRepo),
          collectionsRepositoryProvider.overrideWithValue(
            _FakeCollectionsRepository(const <UserCollection>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: QuickSaveSheet(
              initialSharedText: 'https://youtube.com/watch?v=abc123',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(find.text('Already saved in your vault'), findsOneWidget);
    expect(find.text('Riverpod State Management'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('displays error banner honestly when saving fails', (
    WidgetTester tester,
  ) async {
    final _FakeSavingRepository savingRepo = _FakeSavingRepository(
      errorMessage: 'Backend unreachable',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiBaseUrlProvider.overrideWithValue('https://api.savebox.test'),
          savingRepositoryProvider.overrideWithValue(savingRepo),
          collectionsRepositoryProvider.overrideWithValue(
            _FakeCollectionsRepository(const <UserCollection>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: QuickSaveSheet(
              initialSharedText: 'https://dart.dev/guides',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(find.text('Could not save link'), findsOneWidget);
    expect(find.text('Backend unreachable'), findsOneWidget);
  });

  testWidgets('opens QuickSaveSheet from HomeDashboardScreen and LibraryScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_EmptyLibraryRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const HomeDashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quick Save'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickSaveSheet), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickSaveSheet), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_EmptyLibraryRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LibraryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Quick Save'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickSaveSheet), findsOneWidget);
  });

  testWidgets('SaveboxApp opens QuickSaveSheet automatically when share intent arrives', (
    WidgetTester tester,
  ) async {
    final _TestShareIntentSource shareSource = _TestShareIntentSource(
      <SharedMediaFile>[
        SharedMediaFile(
          path: 'https://www.instagram.com/reel/C8abc123/',
          type: SharedMediaType.url,
        ),
      ],
    );
    addTearDown(shareSource.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shareIntentSourceProvider.overrideWithValue(shareSource),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(QuickSaveSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(QuickSaveSheet),
        matching: find.text('https://www.instagram.com/reel/C8abc123/'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(QuickSaveSheet),
        matching: find.text('Instagram'),
      ),
      findsOneWidget,
    );
  });
}
