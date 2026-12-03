import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/empty_state_card.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/library/presentation/widgets/library_item_card.dart';
import 'package:savebox/features/library/presentation/widgets/library_item_detail_sheet.dart';
import 'package:savebox/features/saving/presentation/widgets/quick_save_sheet.dart';

/// Library tab screen supporting platform/category/favorite filtering, sorting,
/// honest unconfigured-cloud and empty states, and item detail/metadata editing.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({
    this.onLaunchUrl,
    super.key,
  });

  /// Optional override for URL launching, primarily used in widget tests.
  final LibraryUrlLauncher? onLaunchUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LibraryFilterState filter = ref.watch(libraryFilterProvider);
    final AsyncValue<LibraryViewState> libraryAsync =
        ref.watch(libraryControllerProvider);
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState session = ref.watch(authSessionStateProvider);
    final List<String> categories = libraryAsync.maybeWhen(
      data: (LibraryViewState data) => data.availableCategories,
      orElse: () => const <String>[],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          IconButton(
            tooltip: 'Favorites only',
            onPressed: () =>
                ref.read(libraryFilterProvider.notifier).toggleFavoritesOnly(),
            icon: Icon(
              filter.favoritesOnly ? Icons.favorite : Icons.favorite_border,
              color: filter.favoritesOnly
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
          PopupMenuButton<LibrarySortOrder>(
            tooltip: 'Sort library',
            icon: const Icon(Icons.sort),
            initialValue: filter.sortOrder,
            onSelected: (LibrarySortOrder order) =>
                ref.read(libraryFilterProvider.notifier).setSortOrder(order),
            itemBuilder: (BuildContext context) =>
                <PopupMenuEntry<LibrarySortOrder>>[
              _buildSortMenuItem(
                LibrarySortOrder.newestFirst,
                'Newest first',
                filter.sortOrder,
              ),
              _buildSortMenuItem(
                LibrarySortOrder.oldestFirst,
                'Oldest first',
                filter.sortOrder,
              ),
              _buildSortMenuItem(
                LibrarySortOrder.titleAscending,
                'Title (A–Z)',
                filter.sortOrder,
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Quick Save',
        onPressed: () => QuickSaveSheet.show(context),
        child: const Icon(Icons.add_link),
      ),
      body: Column(
        children: [
          _LibraryFilterBar(
            filter: filter,
            categories: categories,
          ),
          Expanded(
            child: libraryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stackTrace) => ListView(
                padding: AppSpacing.pagePadding,
                children: [
                  EmptyStateCard(
                    icon: Icons.error_outline,
                    title: 'Could not load library',
                    description: error.toString(),
                    actionLabel: 'Retry',
                    onAction: () =>
                        ref.read(libraryControllerProvider.notifier).refresh(),
                  ),
                ],
              ),
              data: (LibraryViewState viewState) {
                if (viewState.items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () =>
                        ref.read(libraryControllerProvider.notifier).refresh(),
                    child: ListView(
                      padding: AppSpacing.pagePadding,
                      children: [
                        if (!isCloudConfigured)
                          const EmptyStateCard(
                            icon: Icons.cloud_off_outlined,
                            title: 'Cloud library not configured',
                            description:
                                'Supabase credentials were not provided in this build. Pass --dart-define=SAVEBOX_SUPABASE_URL and --dart-define=SAVEBOX_SUPABASE_ANON_KEY to load and edit your saved library.',
                          )
                        else if (session.isConfigured && !session.isAuthenticated)
                          const EmptyStateCard(
                            icon: Icons.lock_outline,
                            title: 'Sign in to view your library',
                            description:
                                'Sign in with your SAVEBOX account to view, filter, and edit your saved posts, videos, and articles.',
                          )
                        else if (filter.hasActiveFilters)
                          EmptyStateCard(
                            icon: Icons.filter_list_off_outlined,
                            title: 'No matching items',
                            description:
                                'No saved items match your active platform, category, or favorite filters.',
                            actionLabel: 'Clear filters',
                            onAction: () => ref
                                .read(libraryFilterProvider.notifier)
                                .clearFilters(),
                          )
                        else
                          const EmptyStateCard(
                            icon: Icons.bookmarks_outlined,
                            title: 'Your library is empty',
                            description:
                                'Saved posts, videos, and articles from all supported platforms will appear here once added to your vault.',
                          ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () =>
                      ref.read(libraryControllerProvider.notifier).refresh(),
                  child: ListView.separated(
                    padding: AppSpacing.pagePadding,
                    itemCount: viewState.items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.xs),
                    itemBuilder: (BuildContext context, int index) {
                      final SavedItem item = viewState.items[index];
                      return LibraryItemCard(
                        item: item,
                        onTap: () => LibraryItemDetailSheet.show(
                          context,
                          item: item,
                          onLaunchUrl: onLaunchUrl,
                        ),
                        onToggleFavorite: () => _handleQuickFavorite(
                          context,
                          ref,
                          item,
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<LibrarySortOrder> _buildSortMenuItem(
    LibrarySortOrder value,
    String label,
    LibrarySortOrder active,
  ) {
    return PopupMenuItem<LibrarySortOrder>(
      value: value,
      child: Row(
        children: [
          Icon(
            value == active ? Icons.check : Icons.radio_button_unchecked,
            size: 18,
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(label),
        ],
      ),
    );
  }

  Future<void> _handleQuickFavorite(
    BuildContext context,
    WidgetRef ref,
    SavedItem item,
  ) async {
    try {
      await ref.read(libraryControllerProvider.notifier).toggleFavorite(item);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }
}

class _LibraryFilterBar extends ConsumerWidget {
  const _LibraryFilterBar({
    required this.filter,
    required this.categories,
  });

  final LibraryFilterState filter;
  final List<String> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LibraryFilterNotifier notifier =
        ref.read(libraryFilterProvider.notifier);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: filter.platform == null,
                  onSelected: (_) => notifier.setPlatform(null),
                ),
              ),
              for (final SocialPlatform platform in SocialPlatform.values)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: ChoiceChip(
                    avatar: Icon(
                      platform.icon,
                      size: 16,
                      color: filter.platform == platform
                          ? Theme.of(context).colorScheme.primary
                          : platform.adaptiveAccentColor(
                              Theme.of(context).brightness,
                            ),
                    ),
                    label: Text(platform.label),
                    selected: filter.platform == platform,
                    onSelected: (bool selected) =>
                        notifier.setPlatform(selected ? platform : null),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs),
                child: FilterChip(
                  label: const Text('Favorites'),
                  selected: filter.favoritesOnly,
                  onSelected: notifier.setFavoritesOnly,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs),
                child: FilterChip(
                  label: const Text('Archived'),
                  selected: filter.includeArchived,
                  onSelected: notifier.setIncludeArchived,
                ),
              ),
              for (final String category in categories)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: ChoiceChip(
                    label: Text(category),
                    selected: filter.category == category,
                    onSelected: (bool selected) =>
                        notifier.setCategory(selected ? category : null),
                  ),
                ),
              if (filter.hasActiveFilters)
                ActionChip(
                  avatar: const Icon(Icons.clear, size: 16),
                  label: const Text('Clear'),
                  onPressed: notifier.clearFilters,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        const Divider(height: 1),
      ],
    );
  }
}
