import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/empty_state_card.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/application/search_controller.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:url_launcher/url_launcher.dart';

/// Search tab supporting PostgreSQL full-text keyword search, platform chips,
/// and honest Phase 4 semantic-search dependency messaging.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _queryController;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(
      text: ref.read(searchControllerProvider).queryText,
    );
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _runSearch() {
    ref.read(searchControllerProvider.notifier).executeSearch(_queryController.text);
  }

  void _clearAll() {
    _queryController.clear();
    ref.read(searchControllerProvider.notifier).clearSearch();
  }

  @override
  Widget build(BuildContext context) {
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState session = ref.watch(authSessionStateProvider);
    final SearchState searchState = ref.watch(searchControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onChanged: (String value) {
                    ref
                        .read(searchControllerProvider.notifier)
                        .updateQueryText(value);
                  },
                  onSubmitted: (_) => _runSearch(),
                  decoration: InputDecoration(
                    hintText: 'Search titles, notes, #tags, authors...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (searchState.queryText.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear query',
                            onPressed: _clearAll,
                            icon: const Icon(Icons.close),
                          ),
                        IconButton(
                          tooltip: 'Run search',
                          onPressed: _runSearch,
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SegmentedButton<SearchMode>(
                  segments: const [
                    ButtonSegment<SearchMode>(
                      value: SearchMode.keyword,
                      label: Text('Keyword'),
                      icon: Icon(Icons.manage_search),
                    ),
                    ButtonSegment<SearchMode>(
                      value: SearchMode.semantic,
                      label: Text('Semantic (AI)'),
                      icon: Icon(Icons.auto_awesome_outlined),
                    ),
                  ],
                  selected: <SearchMode>{searchState.mode},
                  onSelectionChanged: (Set<SearchMode> selection) {
                    ref
                        .read(searchControllerProvider.notifier)
                        .setMode(selection.first);
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                _SearchPlatformChips(
                  selectedPlatform: searchState.selectedPlatform,
                  onSelected: (SocialPlatform? platform) {
                    ref
                        .read(searchControllerProvider.notifier)
                        .selectPlatform(platform);
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _buildResultsArea(
              context: context,
              isCloudConfigured: isCloudConfigured,
              session: session,
              searchState: searchState,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsArea({
    required BuildContext context,
    required bool isCloudConfigured,
    required AuthSessionState session,
    required SearchState searchState,
  }) {
    if (searchState.mode == SearchMode.semantic &&
        searchState.semanticUnavailableReason != null) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: [
          EmptyStateCard(
            icon: Icons.auto_awesome_outlined,
            title: 'Semantic search requires Phase 4 backend',
            description: searchState.semanticUnavailableReason!,
            actionLabel: 'Switch to Keyword Search',
            onAction: () => ref
                .read(searchControllerProvider.notifier)
                .setMode(SearchMode.keyword),
          ),
        ],
      );
    }

    if (!isCloudConfigured) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: const [
          EmptyStateCard(
            icon: Icons.cloud_off_outlined,
            title: 'Cloud search is not configured',
            description:
                'Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY to search saved items with PostgreSQL full-text search (search_vector).',
          ),
        ],
      );
    }

    if (session.isConfigured && !session.isAuthenticated) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: const [
          EmptyStateCard(
            icon: Icons.lock_outline,
            title: 'Sign in to search your vault',
            description:
                'Sign in with your SAVEBOX account to run full-text queries across your saved links and notes.',
          ),
        ],
      );
    }

    if (searchState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (searchState.errorMessage != null) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: [
          EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Search failed',
            description: searchState.errorMessage!,
            actionLabel: 'Retry',
            onAction: _runSearch,
          ),
        ],
      );
    }

    if (!searchState.hasSearched) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: const [
          EmptyStateCard(
            icon: Icons.manage_search_outlined,
            title: 'Search your saved vault',
            description:
                'Enter keywords or pick a platform chip to search across titles, descriptions, AI summaries, notes, authors, and #hashtags.',
          ),
        ],
      );
    }

    if (searchState.results.isEmpty) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: [
          EmptyStateCard(
            icon: Icons.search_off_outlined,
            title: 'No matching items found',
            description:
                'Try different keywords or clear your active platform filter.',
            actionLabel: 'Clear filters',
            onAction: _clearAll,
          ),
        ],
      );
    }

    return ListView.separated(
      padding: AppSpacing.pagePadding,
      itemCount: searchState.results.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
      itemBuilder: (BuildContext context, int index) {
        final SearchResult result = searchState.results[index];
        return _SearchResultCard(
          result: result,
          onTap: () => _openSourceUrl(context, result.item.sourceUrl),
        );
      },
    );
  }

  Future<void> _openSourceUrl(BuildContext context, String rawUrl) async {
    final Uri? uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid item URL.')),
      );
      return;
    }
    final bool launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open source link.')),
      );
    }
  }
}

class _SearchPlatformChips extends StatelessWidget {
  const _SearchPlatformChips({
    required this.selectedPlatform,
    required this.onSelected,
  });

  final SocialPlatform? selectedPlatform;
  final ValueChanged<SocialPlatform?> onSelected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: ChoiceChip(
              label: const Text('All'),
              selected: selectedPlatform == null,
              onSelected: (_) => onSelected(null),
            ),
          ),
          for (final SocialPlatform platform in SocialPlatform.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: ChoiceChip(
                avatar: Icon(
                  platform.icon,
                  size: 16,
                  color: selectedPlatform == platform
                      ? theme.colorScheme.primary
                      : platform.adaptiveAccentColor(theme.brightness),
                ),
                label: Text(platform.label),
                selected: selectedPlatform == platform,
                onSelected: (bool isSelected) {
                  onSelected(isSelected ? platform : null);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchResultCard extends StatelessWidget {
  const _SearchResultCard({
    required this.result,
    required this.onTap,
  });

  final SearchResult result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final SavedItem item = result.item;
    final String displayTitle =
        item.title.trim().isNotEmpty ? item.title : item.sourceUrl;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Padding(
          padding: AppSpacing.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PlatformBadge(platform: item.platform, compact: true),
                  const SizedBox(width: AppSpacing.xs),
                  if (item.category != null && item.category!.isNotEmpty)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: AppSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: AppRadius.chip,
                        ),
                        child: Text(
                          item.category!,
                          style: theme.textTheme.labelMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Icon(
                    Icons.open_in_new,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                displayTitle,
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (result.matchedSnippet != null &&
                  result.matchedSnippet!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  result.matchedSnippet!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: AppSpacing.xxs),
              Text(
                item.sourceUrl,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.hashtags.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: item.hashtags.take(4).map((String tag) {
                    final String label = tag.startsWith('#') ? tag : '#$tag';
                    return Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
