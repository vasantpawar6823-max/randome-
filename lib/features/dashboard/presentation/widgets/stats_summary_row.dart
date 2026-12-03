import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';

/// Displays key counts for total saves, collections, and offline-cached items.
class StatsSummaryRow extends StatelessWidget {
  const StatsSummaryRow({
    required this.totalSavedCount,
    required this.totalCollectionsCount,
    required this.offlineCachedCount,
    super.key,
  });

  final int totalSavedCount;
  final int totalCollectionsCount;
  final int offlineCachedCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatTile(
            label: 'Saved',
            value: totalSavedCount,
            icon: Icons.bookmark_outline,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: _StatTile(
            label: 'Collections',
            value: totalCollectionsCount,
            icon: Icons.folder_outlined,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: _StatTile(
            label: 'Offline',
            value: offlineCachedCount,
            icon: Icons.offline_pin_outlined,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final int value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: colors.primary),
            const SizedBox(height: AppSpacing.xs),
            Text('$value', style: theme.textTheme.titleLarge),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
