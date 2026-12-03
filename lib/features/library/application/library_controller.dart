import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/database_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/storage/thumbnail_cache_service.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/library/data/repositories/fastapi_ai_enrichment_repository.dart';
import 'package:savebox/features/library/data/repositories/offline_first_library_repository.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/ai_enrichment_repository.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/saving/application/saving_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Provides the active [LibraryRepository] backed by Supabase and Drift offline cache.
final libraryRepositoryProvider = Provider<LibraryRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final SupabaseLibraryRepository remote = SupabaseLibraryRepository(client);
  final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
  final String? userId = ref.watch(authSessionStateProvider).user?.id;
  if (db == null || userId == null) {
    return remote;
  }
  final ThumbnailCacheService? thumbCache =
      ref.watch(thumbnailCacheServiceProvider);
  return OfflineFirstLibraryRepository(
    remote: remote,
    database: db,
    userId: userId,
    thumbnailCache: thumbCache,
    onOfflineFallback: (String error) {
      unawaited(
        ref.read(syncControllerProvider.notifier).markOfflinePending(
              userId,
              error,
            ),
      );
    },
  );
});

/// Provides the [AiEnrichmentRepository] backed by the FastAPI AI endpoint.
final aiEnrichmentRepositoryProvider = Provider<AiEnrichmentRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String apiBaseUrl = ref.watch(apiBaseUrlProvider);
  final FastApiAiEnrichmentRepository repository = FastApiAiEnrichmentRepository(
    supabaseClient: client,
    apiBaseUrl: apiBaseUrl,
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// Active filter and sort selections for the Library screen.
@immutable
class LibraryFilterState {
  const LibraryFilterState({
    this.platform,
    this.category,
    this.favoritesOnly = false,
    this.includeArchived = false,
    this.sortOrder = LibrarySortOrder.newestFirst,
  });

  final SocialPlatform? platform;
  final String? category;
  final bool favoritesOnly;
  final bool includeArchived;
  final LibrarySortOrder sortOrder;

  /// Whether any narrowing filter is currently active.
  bool get hasActiveFilters =>
      platform != null ||
      (category != null && category!.isNotEmpty) ||
      favoritesOnly ||
      includeArchived;

  /// Converts this filter state into a repository [LibraryQuery].
  LibraryQuery toQuery({int limit = 50, int offset = 0}) {
    return LibraryQuery(
      platform: platform,
      category: category,
      favoritesOnly: favoritesOnly,
      includeArchived: includeArchived,
      sortOrder: sortOrder,
      limit: limit,
      offset: offset,
    );
  }

  LibraryFilterState copyWith({
    SocialPlatform? platform,
    String? category,
    bool? favoritesOnly,
    bool? includeArchived,
    LibrarySortOrder? sortOrder,
    bool clearPlatform = false,
    bool clearCategory = false,
  }) {
    return LibraryFilterState(
      platform: clearPlatform ? null : (platform ?? this.platform),
      category: clearCategory ? null : (category ?? this.category),
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      includeArchived: includeArchived ?? this.includeArchived,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryFilterState &&
          runtimeType == other.runtimeType &&
          platform == other.platform &&
          category == other.category &&
          favoritesOnly == other.favoritesOnly &&
          includeArchived == other.includeArchived &&
          sortOrder == other.sortOrder;

  @override
  int get hashCode => Object.hash(
        platform,
        category,
        favoritesOnly,
        includeArchived,
        sortOrder,
      );
}

/// Manages active filters and sorting for the Library view.
class LibraryFilterNotifier extends Notifier<LibraryFilterState> {
  @override
  LibraryFilterState build() => const LibraryFilterState();

  /// Sets or clears the selected [SocialPlatform] filter.
  void setPlatform(SocialPlatform? platform) {
    state = platform == null
        ? state.copyWith(clearPlatform: true)
        : state.copyWith(platform: platform);
  }

  /// Sets or clears the selected category filter.
  void setCategory(String? category) {
    final String? normalized = category?.trim();
    state = (normalized == null || normalized.isEmpty)
        ? state.copyWith(clearCategory: true)
        : state.copyWith(category: normalized);
  }

  /// Enables or disables the favorites-only filter.
  void setFavoritesOnly(bool value) {
    state = state.copyWith(favoritesOnly: value);
  }

  /// Toggles the favorites-only filter.
  void toggleFavoritesOnly() {
    state = state.copyWith(favoritesOnly: !state.favoritesOnly);
  }

  /// Enables or disables showing archived items.
  void setIncludeArchived(bool value) {
    state = state.copyWith(includeArchived: value);
  }

  /// Toggles showing archived items.
  void toggleIncludeArchived() {
    state = state.copyWith(includeArchived: !state.includeArchived);
  }

  /// Updates the active [LibrarySortOrder].
  void setSortOrder(LibrarySortOrder order) {
    state = state.copyWith(sortOrder: order);
  }

  /// Resets all filter selections while keeping the current sort order.
  void clearFilters() {
    state = LibraryFilterState(sortOrder: state.sortOrder);
  }
}

/// Exposes [LibraryFilterNotifier] to the Library presentation layer.
final libraryFilterProvider =
    NotifierProvider<LibraryFilterNotifier, LibraryFilterState>(
  LibraryFilterNotifier.new,
);

/// Loaded library items paired with discovered categories for filter chips.
@immutable
class LibraryViewState {
  const LibraryViewState({
    required this.items,
    required this.availableCategories,
  });

  final List<SavedItem> items;
  final List<String> availableCategories;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryViewState &&
          runtimeType == other.runtimeType &&
          listEquals(items, other.items) &&
          listEquals(availableCategories, other.availableCategories);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(items),
        Object.hashAll(availableCategories),
      );
}

/// Manages asynchronous loading, refreshing, editing, and deletion of saved items.
class LibraryController extends AsyncNotifier<LibraryViewState> {
  final Set<String> _knownCategories = <String>{};
  String? _lastUserId;

  @override
  Future<LibraryViewState> build() async {
    final LibraryRepository repository = ref.watch(libraryRepositoryProvider);
    final LibraryFilterState filter = ref.watch(libraryFilterProvider);
    final AuthSessionState authSession = ref.watch(authSessionStateProvider);

    final String? currentUserId = authSession.user?.id;
    if (_lastUserId != currentUserId) {
      _knownCategories.clear();
      _lastUserId = currentUserId;
    }

    return _load(repository, filter);
  }

  /// Reloads the library using the active filter and sort selections.
  Future<void> refresh() async {
    final LibraryRepository repository = ref.read(libraryRepositoryProvider);
    final LibraryFilterState filter = ref.read(libraryFilterProvider);
    state = const AsyncLoading<LibraryViewState>();
    final AsyncValue<LibraryViewState> next = await AsyncValue.guard(
      () => _load(repository, filter),
    );
    if (!ref.mounted) return;
    state = next;
  }

  /// Applies [patch] to the item identified by [id] and updates the local list.
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    final LibraryRepository repository = ref.read(libraryRepositoryProvider);
    final SavedItem updated = await repository.updateItem(id, patch);
    if (!ref.mounted) return updated;
    _applyUpdatedItem(updated);
    return updated;
  }

  /// Triggers server-side AI enrichment for [id] while preserving user edits.
  Future<AiEnrichmentOutcome> enrichItem(String id) async {
    final AiEnrichmentRepository aiRepository =
        ref.read(aiEnrichmentRepositoryProvider);
    final AiEnrichmentOutcome outcome = await aiRepository.enrichItem(id);
    if (!ref.mounted) return outcome;
    _applyUpdatedItem(outcome.item);
    return outcome;
  }

  void _applyUpdatedItem(SavedItem updated) {
    final LibraryFilterState filter = ref.read(libraryFilterProvider);
    final LibraryViewState? current = state.asData?.value;
    if (current != null) {
      final bool matchesFilter = _matchesFilter(updated, filter);
      final List<SavedItem> nextItems = <SavedItem>[
        for (final SavedItem item in current.items)
          if (item.id == updated.id) ...[
            if (matchesFilter) updated,
          ] else
            item,
      ];
      _recordCategories(nextItems, replaceWhenUnfiltered: false);
      state = AsyncData<LibraryViewState>(
        LibraryViewState(
          items: _sortItems(nextItems, filter.sortOrder),
          availableCategories: _sortedCategories(),
        ),
      );
    }

    ref.invalidate(dashboardControllerProvider);
  }

  /// Toggles the favorite flag for [item].
  Future<SavedItem> toggleFavorite(SavedItem item) {
    return updateItem(
      item.id,
      SavedItemPatch(isFavorite: !item.isFavorite),
    );
  }

  /// Toggles the archived flag for [item].
  Future<SavedItem> toggleArchive(SavedItem item) {
    return updateItem(
      item.id,
      SavedItemPatch(isArchived: !item.isArchived),
    );
  }

  /// Permanently deletes the saved item identified by [id].
  Future<void> deleteItem(String id) async {
    final LibraryRepository repository = ref.read(libraryRepositoryProvider);
    await repository.deleteItem(id);
    if (!ref.mounted) return;

    final LibraryViewState? current = state.asData?.value;
    if (current != null) {
      final List<SavedItem> nextItems = current.items
          .where((SavedItem item) => item.id != id)
          .toList();
      state = AsyncData<LibraryViewState>(
        LibraryViewState(
          items: nextItems,
          availableCategories: current.availableCategories,
        ),
      );
    }

    ref.invalidate(dashboardControllerProvider);
  }

  Future<LibraryViewState> _load(
    LibraryRepository repository,
    LibraryFilterState filter,
  ) async {
    final List<SavedItem> items =
        await repository.fetchItems(query: filter.toQuery());
    _recordCategories(
      items,
      replaceWhenUnfiltered: !filter.hasActiveFilters,
    );
    return LibraryViewState(
      items: items,
      availableCategories: _sortedCategories(),
    );
  }

  void _recordCategories(
    List<SavedItem> items, {
    required bool replaceWhenUnfiltered,
  }) {
    if (replaceWhenUnfiltered) {
      _knownCategories.clear();
    }
    for (final SavedItem item in items) {
      final String? category = item.category?.trim();
      if (category != null && category.isNotEmpty) {
        _knownCategories.add(category);
      }
    }
  }

  List<String> _sortedCategories() {
    final List<String> categories = _knownCategories.toList()
      ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return categories;
  }

  bool _matchesFilter(SavedItem item, LibraryFilterState filter) {
    if (filter.platform != null && item.platform != filter.platform) {
      return false;
    }
    if (filter.category != null &&
        filter.category!.isNotEmpty &&
        item.category != filter.category) {
      return false;
    }
    if (filter.favoritesOnly && !item.isFavorite) {
      return false;
    }
    if (!filter.includeArchived && item.isArchived) {
      return false;
    }
    return true;
  }

  List<SavedItem> _sortItems(List<SavedItem> items, LibrarySortOrder order) {
    final List<SavedItem> sorted = List<SavedItem>.of(items);
    switch (order) {
      case LibrarySortOrder.newestFirst:
        sorted.sort((SavedItem a, SavedItem b) => b.savedAt.compareTo(a.savedAt));
      case LibrarySortOrder.oldestFirst:
        sorted.sort((SavedItem a, SavedItem b) => a.savedAt.compareTo(b.savedAt));
      case LibrarySortOrder.titleAscending:
        sorted.sort(
          (SavedItem a, SavedItem b) =>
              a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }
    return sorted;
  }
}

/// Exposes [LibraryController] to the Library presentation layer.
final libraryControllerProvider =
    AsyncNotifierProvider<LibraryController, LibraryViewState>(
  LibraryController.new,
  retry: (int retryCount, Object error) => null,
);
