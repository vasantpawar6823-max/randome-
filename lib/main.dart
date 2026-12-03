import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/app.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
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
}) {
  return <Override>[
    if (sharedPreferences != null)
      sharedPreferencesProvider.overrideWithValue(sharedPreferences),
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
  await initializeSupabaseIfConfigured();
  runApp(
    ProviderScope(
      overrides: buildAppProviderOverrides(sharedPreferences: prefs),
      child: const SaveboxApp(),
    ),
  );
}
