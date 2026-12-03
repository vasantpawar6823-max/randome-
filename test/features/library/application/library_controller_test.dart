import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';

class _InMemoryLibraryRepository implements LibraryRepository {
  _InMemoryLibraryRepository(List<SavedItem> initialItems)
      : _items = List<SavedItem>.of(initialItems);

  final List<SavedItem> _items;
  bool shouldThrowOnFetch = false;
  bool shouldThrowOnUpdate = false;

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    if (shouldThrowOnFetch) {
      throw StateError('Simulated fetch failure');
    }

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
    if (shouldThrowOnUpdate) {
      throw StateError('Simulated update failure');
    }
    final int index = _items.indexWhere((SavedItem item) => item.id == id);
    if (index == -1) {
      throw StateError('Item not found');
    }
    final SavedItem existing = _items[index];
    final Set<String> nextEdited = patch.editedFieldsOverride ??
        <String>{...existing.editedFields, ...patch.touchedMetadataFields};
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
      editedFields: nextEdited,
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteItem(String id) async {
    _items.removeWhere((SavedItem item) => item.id == id);
  }
}

List<SavedItem> _sampleItems() {
  return <SavedItem>[
    SavedItem(
      id: 'item-1',
      userId: 'user-1',
      sourceUrl: 'https://youtube.com/watch?v=1',
      platform: SocialPlatform.youtube,
      title: 'Zeta Video Tutorial',
      category: 'Engineering',
      hashtags: const <String>['flutter'],
      isFavorite: true,
      savedAt: DateTime.utc(2026, 11, 10),
    ),
    SavedItem(
      id: 'item-2',
      userId: 'user-1',
      sourceUrl: 'https://instagram.com/p/2',
      platform: SocialPlatform.instagram,
      title: 'Alpha Design Post',
      category: 'Design',
      hashtags: const <String>['ui'],
      isFavorite: false,
      savedAt: DateTime.utc(2026, 11, 12),
    ),
    SavedItem(
      id: 'item-3',
      userId: 'user-1',
      sourceUrl: 'https://x.com/user/status/3',
      platform: SocialPlatform.x,
      title: 'Archived Thread',
      category: 'Engineering',
      isArchived: true,
      savedAt: DateTime.utc(2026, 11, 15),
    ),
  ];
}

void main() {
  group('LibraryController & LibraryFilterNotifier', () {
    test('loads non-archived items, tracks categories, and applies filters & sort', () async {
      final _InMemoryLibraryRepository repository =
          _InMemoryLibraryRepository(_sampleItems());
      final ProviderContainer container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final LibraryViewState initial =
          await container.read(libraryControllerProvider.future);
      expect(initial.items.map((SavedItem i) => i.id), <String>['item-2', 'item-1']);
      expect(initial.availableCategories, <String>['Design', 'Engineering']);

      // Filter by favorites
      container.read(libraryFilterProvider.notifier).setFavoritesOnly(true);
      final LibraryViewState favs =
          await container.read(libraryControllerProvider.future);
      expect(favs.items.map((SavedItem i) => i.id), <String>['item-1']);

      // Clear filters and sort by title ascending
      container.read(libraryFilterProvider.notifier)
        ..clearFilters()
        ..setSortOrder(LibrarySortOrder.titleAscending);
      final LibraryViewState sorted =
          await container.read(libraryControllerProvider.future);
      expect(sorted.items.map((SavedItem i) => i.id), <String>['item-2', 'item-1']);

      // Include archived items
      container.read(libraryFilterProvider.notifier).setIncludeArchived(true);
      final LibraryViewState withArchived =
          await container.read(libraryControllerProvider.future);
      expect(withArchived.items.length, 3);
    });

    test('updates metadata, toggles favorite/archive, and deletes items', () async {
      final _InMemoryLibraryRepository repository =
          _InMemoryLibraryRepository(_sampleItems());
      final ProviderContainer container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      await container.read(libraryControllerProvider.future);

      final SavedItem updated = await container
          .read(libraryControllerProvider.notifier)
          .updateItem(
            'item-2',
            const SavedItemPatch(
              title: 'Alpha Design Updated',
              userNotes: 'Great spacing ideas',
            ),
          );
      expect(updated.title, 'Alpha Design Updated');
      expect(updated.editedFields, <String>{'title', 'user_notes'});

      // Archiving hides the item when includeArchived is false
      await container
          .read(libraryControllerProvider.notifier)
          .toggleArchive(updated);
      final LibraryViewState afterArchive =
          container.read(libraryControllerProvider).requireValue;
      expect(afterArchive.items.any((SavedItem i) => i.id == 'item-2'), isFalse);

      // Deleting removes item permanently
      await container
          .read(libraryControllerProvider.notifier)
          .deleteItem('item-1');
      final LibraryViewState afterDelete =
          container.read(libraryControllerProvider).requireValue;
      expect(afterDelete.items, isEmpty);
    });

    test('preserves loaded list if update fails and surfaces fetch errors', () async {
      final _InMemoryLibraryRepository repository =
          _InMemoryLibraryRepository(_sampleItems());
      final ProviderContainer container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      await container.read(libraryControllerProvider.future);

      repository.shouldThrowOnUpdate = true;
      await expectLater(
        container.read(libraryControllerProvider.notifier).updateItem(
              'item-1',
              const SavedItemPatch(title: 'Should Fail'),
            ),
        throwsStateError,
      );
      expect(container.read(libraryControllerProvider).hasValue, isTrue);

      repository.shouldThrowOnFetch = true;
      await container.read(libraryControllerProvider.notifier).refresh();
      expect(container.read(libraryControllerProvider).hasError, isTrue);
    });
  });
}
