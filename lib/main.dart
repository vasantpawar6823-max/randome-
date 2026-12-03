import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/app.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/storage/database_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Builds root [ProviderScope] overrides connecting persistence and auth
/// into shared core and settings providers.
List<Override> buildAppProviderOverrides({
  SharedPreferences? sharedPreferences,
  SaveboxDatabase? localDatabase,
}) {
  return <Override>[
    if (sharedPreferences != null)
      sharedPreferencesProvider.overrideWithValue(sharedPreferences),
    if (localDatabase != null)
      localDatabaseProvider.overrideWithValue(localDatabase),
    if (localDatabase != null)
      settingsEnvironmentStatusProvider.overrideWith((Ref ref) {
        final bool isCloudConfigured = ref.watch(settingsCloudConfiguredProvider);
        final bool isApiConfigured = ref.watch(settingsApiConfiguredProvider);
        final SyncStatus sync = ref.watch(syncControllerProvider);
        final String summary = sync.pendingOutboxCount > 0
            ? 'Active — ${sync.cachedItemsCount} cached items, ${sync.pendingOutboxCount} pending sync'
            : 'Active — ${sync.cachedItemsCount} cached items synced';
        return SettingsEnvironmentStatus(
          isCloudConfigured: isCloudConfigured,
          isApiConfigured: isApiConfigured,
          isOfflineStorageReady: true,
          offlineStorageSummary: summary,
        );
      }),
    settingsAccountStatusProvider.overrideWith((Ref ref) {
      final AuthSessionState auth = ref.watch(authSessionStateProvider);
      return SettingsAccountStatus(
        isCloudConfigured: auth.isConfigured,
        isSignedIn: auth.isAuthenticated,
        displayName: auth.user?.displayName,
        email: auth.user?.email,
      );
    }),
    settingsAccountActionProvider.overrideWith((Ref ref) {
      final AuthSessionState auth = ref.watch(authSessionStateProvider);
      if (!auth.isConfigured) {
        return null;
      }
      if (auth.isAuthenticated) {
        return SettingsAccountAction(
          label: 'Sign Out',
          onPressed: () {
            unawaited(ref.read(authControllerProvider.notifier).signOut());
          },
        );
      }
      return SettingsAccountAction(
        label: 'Sign In',
        onPressed: () {
          ref.read(appRouterProvider).go(AppRoutes.auth);
        },
      );
    }),
  ];
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final SaveboxDatabase localDb = SaveboxDatabase.open();
  await initializeSupabaseIfConfigured();
  runApp(
    ProviderScope(
      overrides: buildAppProviderOverrides(
        sharedPreferences: prefs,
        localDatabase: localDb,
      ),
      child: const SaveboxApp(),
    ),
  );
}
