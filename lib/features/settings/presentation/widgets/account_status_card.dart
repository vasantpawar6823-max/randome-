import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';

/// Account and authentication status slot rendered inside Settings.
///
/// Reads [settingsAccountStatusProvider] and [settingsAccountActionProvider]
/// so auth state can be plugged in without coupling `features/settings` to
/// `features/auth`.
class AccountStatusCard extends ConsumerWidget {
  const AccountStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SettingsAccountStatus status = ref.watch(settingsAccountStatusProvider);
    final SettingsAccountAction? action = ref.watch(settingsAccountActionProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final ({
      IconData icon,
      String title,
      String subtitle,
      SyncConnectionState pillState,
    }) presentation = _describeStatus(status);

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  presentation.icon,
                  color: status.isSignedIn
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        presentation.title,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        presentation.subtitle,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SyncStatusPill(state: presentation.pillState),
                if (action != null)
                  FilledButton.tonal(
                    onPressed: action.onPressed,
                    child: Text(action.label),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static ({
    IconData icon,
    String title,
    String subtitle,
    SyncConnectionState pillState,
  }) _describeStatus(SettingsAccountStatus status) {
    if (!status.isCloudConfigured) {
      return (
        icon: Icons.person_off_outlined,
        title: 'Local Mode (No Account)',
        subtitle:
            status.statusMessage ??
            'Sign-in is unavailable until Supabase credentials are provided via runtime defines.',
        pillState: SyncConnectionState.notConfigured,
      );
    }

    if (!status.isSignedIn) {
      return (
        icon: Icons.account_circle_outlined,
        title: 'Signed Out',
        subtitle:
            status.statusMessage ??
            'Cloud backend is configured. Sign in to sync your saved items across devices.',
        pillState: SyncConnectionState.localOnly,
      );
    }

    final String primaryName =
        (status.displayName != null && status.displayName!.trim().isNotEmpty)
        ? status.displayName!.trim()
        : (status.email ?? 'Signed in');
    final String secondaryText = status.statusMessage ??
        (status.displayName != null &&
                status.displayName!.trim().isNotEmpty &&
                status.email != null
            ? status.email!
            : 'Cloud sync account connected.');

    return (
      icon: Icons.verified_user_outlined,
      title: primaryName,
      subtitle: secondaryText,
      pillState: SyncConnectionState.synced,
    );
  }
}
