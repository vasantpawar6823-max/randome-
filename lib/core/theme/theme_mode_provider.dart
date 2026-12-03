import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Storage key used to persist the user's [ThemeMode] preference.
const String themeModePrefsKey = 'savebox_theme_mode';

/// Provides the optional [SharedPreferences] instance used for local settings
/// persistence. Defaults to `null` until overridden at app startup or in tests.
final sharedPreferencesProvider = Provider<SharedPreferences?>(
  (Ref ref) => null,
);

/// Controls and persists the active [ThemeMode] across the SAVEBOX application.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final SharedPreferences? prefs = ref.watch(sharedPreferencesProvider);
    return _readThemeMode(prefs);
  }

  /// Updates the application's active theme mode and persists it when
  /// [SharedPreferences] is available.
  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs != null) {
      await prefs.setString(themeModePrefsKey, mode.name);
    }
  }

  static ThemeMode _readThemeMode(SharedPreferences? prefs) {
    final String? storedMode = prefs?.getString(themeModePrefsKey);
    if (storedMode == null) {
      return ThemeMode.system;
    }
    for (final ThemeMode mode in ThemeMode.values) {
      if (mode.name == storedMode) {
        return mode;
      }
    }
    return ThemeMode.system;
  }
}

/// Provides the active [ThemeMode] and allows updating it from Settings.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
