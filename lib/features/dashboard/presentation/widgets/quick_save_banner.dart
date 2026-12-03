import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';

/// Hero card introducing SAVEBOX sharing and quick-capture readiness.
class QuickSaveBanner extends StatelessWidget {
  const QuickSaveBanner({
    required this.onSearchTap,
    required this.onInfoTap,
    this.onQuickSaveTap,
    super.key,
  });

  final VoidCallback onSearchTap;
  final VoidCallback onInfoTap;
  final VoidCallback? onQuickSaveTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colors.primary,
            colors.primary.withValues(alpha: 0.85),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_outlined, color: colors.onPrimary, size: 20),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Universal Content Vault',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onPrimary.withValues(alpha: 0.9),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Save posts, reels, videos & links in one place',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Supports Instagram, YouTube, Facebook, Threads, Pinterest, X, and web articles.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onPrimary.withValues(alpha: 0.88),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              if (onQuickSaveTap != null)
                FilledButton.tonalIcon(
                  onPressed: onQuickSaveTap,
                  icon: const Icon(Icons.add_link, size: 18),
                  label: const Text('Quick Save'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.onPrimary,
                    foregroundColor: colors.primary,
                  ),
                ),
              FilledButton.tonalIcon(
                onPressed: onSearchTap,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Search Vault'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.onPrimary,
                  foregroundColor: colors.primary,
                ),
              ),
              OutlinedButton.icon(
                onPressed: onInfoTap,
                icon: Icon(
                  Icons.ios_share_outlined,
                  size: 18,
                  color: colors.onPrimary,
                ),
                label: Text(
                  'Share Setup',
                  style: TextStyle(color: colors.onPrimary),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: colors.onPrimary.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
