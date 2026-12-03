import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_colors.dart';
import 'package:savebox/core/theme/app_spacing.dart';

/// Connection and synchronization status for the user's SAVEBOX vault.
enum SyncConnectionState {
  notConfigured,
  localOnly,
  synced,
  syncing,
  offline,
}

/// Status pill communicating local/cloud sync readiness in the app header.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({
    required this.state,
    super.key,
  });

  final SyncConnectionState state;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final ({String label, Color color, IconData icon}) spec = switch (state) {
      SyncConnectionState.notConfigured => (
          label: 'Setup Pending',
          color: colors.onSurfaceVariant,
          icon: Icons.cloud_off_outlined,
        ),
      SyncConnectionState.localOnly => (
          label: 'Local Vault',
          color: colors.primary,
          icon: Icons.storage_outlined,
        ),
      SyncConnectionState.synced => (
          label: 'Synced',
          color: AppColors.success,
          icon: Icons.cloud_done_outlined,
        ),
      SyncConnectionState.syncing => (
          label: 'Syncing',
          color: colors.primary,
          icon: Icons.sync,
        ),
      SyncConnectionState.offline => (
          label: 'Offline',
          color: AppColors.warning,
          icon: Icons.wifi_off_outlined,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: spec.color.withValues(alpha: 0.12),
        borderRadius: AppRadius.chip,
        border: Border.all(color: spec.color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(spec.icon, size: 14, color: spec.color),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(
              spec.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: spec.color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
