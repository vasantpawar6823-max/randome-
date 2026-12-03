import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';

/// Action descriptor injected into the Settings account/auth status slot.
class SettingsAccountAction {
  const SettingsAccountAction({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;
}

/// Reports whether Supabase cloud configuration is supplied at runtime.
///
/// Overridable in tests or app wiring without mutating [AppConfig].
final settingsCloudConfiguredProvider = Provider<bool>(
  (Ref ref) => AppConfig.isCloudConfigured,
);

/// Reports whether the backend FastAPI base URL is supplied at runtime.
final settingsApiConfiguredProvider = Provider<bool>(
  (Ref ref) => AppConfig.apiBaseUrl.isNotEmpty,
);

/// Reports whether [ThemeMode] changes are backed by [SharedPreferences].
final isThemePersistedProvider = Provider<bool>(
  (Ref ref) => ref.watch(sharedPreferencesProvider) != null,
);

/// Overridable account/auth status slot for [SettingsScreen].
///
/// Defaults to reflecting [settingsCloudConfiguredProvider] in a signed-out
/// state so `features/settings` remains decoupled from `features/auth`.
final settingsAccountStatusProvider = Provider<SettingsAccountStatus>((Ref ref) {
  final bool isCloudConfigured = ref.watch(settingsCloudConfiguredProvider);
  return SettingsAccountStatus(
    isCloudConfigured: isCloudConfigured,
    isSignedIn: false,
  );
});

/// Optional interactive action slot (e.g., Sign in / Manage account) for the
/// Settings account card.
final settingsAccountActionProvider = Provider<SettingsAccountAction?>(
  (Ref ref) => null,
);

/// Exposes cloud and offline storage status derived from runtime configuration.
final settingsEnvironmentStatusProvider = Provider<SettingsEnvironmentStatus>(
  (Ref ref) {
    final bool isCloudConfigured = ref.watch(settingsCloudConfiguredProvider);
    final bool isApiConfigured = ref.watch(settingsApiConfiguredProvider);
    return SettingsEnvironmentStatus(
      isCloudConfigured: isCloudConfigured,
      isApiConfigured: isApiConfigured,
      isOfflineStorageReady: false,
      offlineStorageSummary:
          'Scheduled for Phase 5 — local SQLite cache and offline sync queue are not enabled yet.',
    );
  },
);
