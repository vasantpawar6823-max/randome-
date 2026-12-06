import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/core/theme/app_colors.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';

/// Card reporting cloud backend configuration and offline storage readiness.
class EnvironmentStatusCard extends ConsumerWidget {
  const EnvironmentStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SettingsEnvironmentStatus env = ref.watch(
      settingsEnvironmentStatusProvider,
    );
    final SyncStatus syncStatus = ref.watch(syncControllerProvider);
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(
              env.isCloudConfigured
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_off_outlined,
              color: env.isCloudConfigured
                  ? AppColors.success
                  : colors.onSurfaceVariant,
            ),
            title: const Text('Cloud Backend (Supabase)'),
            subtitle: Text(
              env.isCloudConfigured
                  ? 'Configured via runtime defines'
                  : 'Not configured — pass SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY via --dart-define',
            ),
          ),
          const Divider(),
          ListTile(
            leading: Icon(
              env.isApiConfigured
                  ? Icons.hub_outlined
                  : Icons.link_off_outlined,
              color: env.isApiConfigured
                  ? AppColors.success
                  : colors.onSurfaceVariant,
            ),
            title: const Text('Metadata & AI Backend (FastAPI)'),
            subtitle: Text(
              env.isApiConfigured
                  ? 'Configured via SAVEBOX_API_BASE_URL'
                  : 'Not configured — pass SAVEBOX_API_BASE_URL via --dart-define',
            ),
          ),
          const Divider(),
          ListTile(
            leading: Icon(
              Icons.storage_outlined,
              color: env.isOfflineStorageReady
                  ? AppColors.success
                  : colors.onSurfaceVariant,
            ),
            title: const Text('Offline Storage (Drift / SQLite)'),
            subtitle: Text(env.offlineStorageSummary),
            trailing: env.isOfflineStorageReady
                ? TextButton.icon(
                    onPressed: syncStatus.isSyncing
                        ? null
                        : () async {
                            await ref
                                .read(syncControllerProvider.notifier)
                                .syncNow();
                            ref.invalidate(dashboardControllerProvider);
                            ref.invalidate(libraryControllerProvider);
                          },
                    icon: syncStatus.isSyncing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync, size: 18),
                    label: Text(syncStatus.isSyncing ? 'Syncing' : 'Sync'),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
