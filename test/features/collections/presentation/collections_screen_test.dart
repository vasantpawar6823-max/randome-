import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/collections/presentation/screens/collections_screen.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

class _WidgetFakeCollectionsRepository implements CollectionsRepository {
  _WidgetFakeCollectionsRepository({
    List<UserCollection>? initialCollections,
    Map<String, List<SavedItem>>? initialItemsByCollection,
  })  : _collections = List<UserCollection>.from(
          initialCollections ?? const <UserCollection>[],
        ),
        _itemsByCollection = initialItemsByCollection ??
            <String, List<SavedItem>>{};

  final List<UserCollection> _collections;
  final Map<String, List<SavedItem>> _itemsByCollection;
  int _nextId = 1;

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
      id: 'col-new-${_nextId++}',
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
    _itemsByCollection[collectionId]?.removeWhere(
      (SavedItem item) => item.id == itemId,
    );
  }

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async =>
      const <String>[];

  Future<List<SavedItem>> fetchItems(String collectionId) async =>
      List<SavedItem>.unmodifiable(
        _itemsByCollection[collectionId] ?? const <SavedItem>[],
      );
}

void main() {
  testWidgets('shows honest unconfigured-cloud state when cloud is off', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const CollectionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud collections not configured'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('supports create, rename, detail view, item removal, and delete', (
    WidgetTester tester,
  ) async {
    final _WidgetFakeCollectionsRepository fakeRepo =
        _WidgetFakeCollectionsRepository(
      initialItemsByCollection: <String, List<SavedItem>>{
        'col-new-1': <SavedItem>[
          SavedItem(
            id: 'item-1',
            userId: 'user-1',
            sourceUrl: 'https://www.youtube.com/watch?v=flutter123',
            platform: SocialPlatform.youtube,
            title: 'Flutter Layout Mastery',
            category: 'Development',
            hashtags: const <String>['flutter'],
            savedAt: DateTime.utc(2026, 2, 1),
          ),
        ],
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          collectionsRepositoryProvider.overrideWithValue(fakeRepo),
          collectionItemsFetcherProvider.overrideWithValue(fakeRepo.fetchItems),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const CollectionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No collections yet'), findsOneWidget);

    await tester.tap(find.text('Create Collection'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Collection name'),
      'Flutter Tutorials',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('Flutter Tutorials'), findsOneWidget);

    // Open collection detail view.
    await tester.tap(find.text('Flutter Tutorials'));
    await tester.pumpAndSettle();

    expect(find.text('Flutter Layout Mastery'), findsOneWidget);

    // Remove item from collection in detail view.
    await tester.tap(find.byTooltip('Remove from collection'));
    await tester.pumpAndSettle();

    expect(find.text('No items in this collection'), findsOneWidget);

    // Go back to CollectionsScreen.
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Rename collection via popup menu.
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename / Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Collection name'),
      'Dart & Flutter',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Dart & Flutter'), findsOneWidget);

    // Delete collection via popup menu + confirmation dialog.
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete "Dart & Flutter"?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('No collections yet'), findsOneWidget);
  });
}
