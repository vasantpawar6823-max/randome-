import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/empty_state_card.dart';
import 'package:savebox/core/widgets/section_header.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/presentation/widgets/collection_preview_card.dart';
import 'package:savebox/features/dashboard/presentation/widgets/platform_filter_strip.dart';
import 'package:savebox/features/dashboard/presentation/widgets/quick_save_banner.dart';
import 'package:savebox/features/dashboard/presentation/widgets/saved_item_card.dart';
import 'package:savebox/features/dashboard/presentation/widgets/stats_summary_row.dart';
import 'package:savebox/features/saving/presentation/widgets/quick_save_sheet.dart';

/// SAVEBOX Home Dashboard displaying vault readiness, filters, collections,
/// and recently saved content.
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<DashboardOverview> overviewAsync =
        ref.watch(dashboardControllerProvider);
    final SyncConnectionState syncState = overviewAsync.maybeWhen(
      data: (DashboardOverview data) => data.syncState,
      orElse: () => SyncConnectionState.notConfigured,
    );

    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final double scaledHeightDelta =
        (textScaler.scale(14) - 14) + (textScaler.scale(12) - 12);
    final double collectionRowHeight =
        122 + scaledHeightDelta.clamp(0.0, 120.0);

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                color: Theme.of(context).colorScheme.primary,
                size: 24,
              ),
              const SizedBox(width: AppSpacing.xs),
              const Text('SAVEBOX'),
            ],
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: SyncStatusPill(state: syncState),
          ),
          IconButton(
            tooltip: 'Search saved content',
            onPressed: () => context.go(AppRoutes.search),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: overviewAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stackTrace) => ListView(
          padding: AppSpacing.pagePadding,
          children: [
            EmptyStateCard(
              icon: Icons.error_outline,
              title: 'Could not load dashboard',
              description: error.toString(),
              actionLabel: 'Retry',
              onAction: () =>
                  ref.read(dashboardControllerProvider.notifier).refresh(),
            ),
          ],
        ),
        data: (DashboardOverview overview) => RefreshIndicator(
          onRefresh: () =>
              ref.read(dashboardControllerProvider.notifier).refresh(),
          child: ListView(
            padding: AppSpacing.pagePadding,
            children: [
              QuickSaveBanner(
                onQuickSaveTap: () => QuickSaveSheet.show(context),
                onSearchTap: () => context.go(AppRoutes.search),
                onInfoTap: () => _showShareSetupSheet(context),
              ),
              const SizedBox(height: AppSpacing.md),
              StatsSummaryRow(
                totalSavedCount: overview.totalSavedCount,
                totalCollectionsCount: overview.totalCollectionsCount,
                offlineCachedCount: overview.offlineCachedCount,
              ),
              const SizedBox(height: AppSpacing.lg),
              SectionHeader(
                title: 'Filter by Platform',
                actionLabel: overview.selectedPlatformFilter != null
                    ? 'Clear'
                    : null,
                onActionTap: overview.selectedPlatformFilter != null
                    ? () => ref
                        .read(dashboardControllerProvider.notifier)
                        .selectPlatform(null)
                    : null,
              ),
              const SizedBox(height: AppSpacing.xs),
              PlatformFilterStrip(
                selectedPlatform: overview.selectedPlatformFilter,
                onSelected: (SocialPlatform? platform) {
                  ref
                      .read(dashboardControllerProvider.notifier)
                      .selectPlatform(platform);
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              SectionHeader(
                title: 'Collections',
                actionLabel: 'See all',
                onActionTap: () => context.go(AppRoutes.collections),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (overview.collections.isEmpty)
                EmptyStateCard(
                  icon: Icons.folder_open_outlined,
                  title: 'No collections yet',
                  description:
                      'Collections you create will appear here for quick access.',
                  actionLabel: 'Open Collections',
                  onAction: () => context.go(AppRoutes.collections),
                )
              else
                SizedBox(
                  height: collectionRowHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: overview.collections.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: AppSpacing.xs),
                    itemBuilder: (BuildContext context, int index) {
                      final CollectionSummary collection =
                          overview.collections[index];
                      return CollectionPreviewCard(
                        collection: collection,
                        onTap: () => context.go(AppRoutes.collections),
                      );
                    },
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              SectionHeader(
                title: overview.selectedPlatformFilter == null
                    ? 'Recent Saves'
                    : 'Recent ${overview.selectedPlatformFilter!.label} Saves',
                actionLabel: 'Library',
                onActionTap: () => context.go(AppRoutes.library),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (overview.recentItems.isEmpty)
                EmptyStateCard(
                  icon: Icons.bookmark_add_outlined,
                  title: overview.selectedPlatformFilter == null
                      ? 'No saved content yet'
                      : 'No ${overview.selectedPlatformFilter!.label} saves yet',
                  description:
                      'Share URLs directly into SAVEBOX once Android/iOS share extensions and Supabase storage are connected in Phases 2–3.',
                )
              else
                Column(
                  children: [
                    for (final SavedItemSummary item in overview.recentItems) ...[
                      SavedItemCard(
                        item: item,
                        onTap: () => context.go(AppRoutes.library),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showShareSetupSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Share Extensions Roadmap',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'OS share-sheet capture is wired for Android and iOS. See docs/SHARING_SETUP.md to finish iOS Share Extension signing, or use Quick Save anytime.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
