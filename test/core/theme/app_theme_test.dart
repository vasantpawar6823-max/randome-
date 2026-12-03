import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AppTheme', () {
    test('light and dark themes use Material 3 and distinct brightness', () {
      final ThemeData light = AppTheme.light;
      final ThemeData dark = AppTheme.dark;

      expect(light.useMaterial3, isTrue);
      expect(dark.useMaterial3, isTrue);
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
    });
  });

  group('ThemeModeNotifier', () {
    test(
      'defaults to ThemeMode.system and updates mode when prefs are null',
      () {
        final ProviderContainer container = ProviderContainer();
        addTearDown(container.dispose);

        expect(container.read(sharedPreferencesProvider), isNull);
        expect(container.read(themeModeProvider), ThemeMode.system);
        container.read(themeModeProvider.notifier).setThemeMode(ThemeMode.dark);
        expect(container.read(themeModeProvider), ThemeMode.dark);
      },
    );

    test('loads persisted ThemeMode from SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        themeModePrefsKey: ThemeMode.dark.name,
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final ProviderContainer container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(themeModeProvider), ThemeMode.dark);
    });

    test(
      'falls back to ThemeMode.system when stored value is invalid',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          themeModePrefsKey: 'unknown_mode',
        });
        final SharedPreferences prefs = await SharedPreferences.getInstance();

        final ProviderContainer container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        expect(container.read(themeModeProvider), ThemeMode.system);
      },
    );

    test(
      'persists ThemeMode changes to SharedPreferences across restarts',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final SharedPreferences prefs = await SharedPreferences.getInstance();

        final ProviderContainer firstContainer = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(firstContainer.dispose);

        expect(firstContainer.read(themeModeProvider), ThemeMode.system);
        await firstContainer
            .read(themeModeProvider.notifier)
            .setThemeMode(ThemeMode.light);

        expect(firstContainer.read(themeModeProvider), ThemeMode.light);
        expect(prefs.getString(themeModePrefsKey), ThemeMode.light.name);

        final ProviderContainer restartedContainer = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(restartedContainer.dispose);

        expect(restartedContainer.read(themeModeProvider), ThemeMode.light);
      },
    );
  });
}
