import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/app.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';
import 'package:savebox/features/settings/presentation/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'SettingsScreen updates and persists ThemeMode on narrow phone screen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final ProviderContainer container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter(initialLocation: '/settings');
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SaveboxApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(find.text('Preference is saved on this device.'), findsOneWidget);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(prefs.getString(themeModePrefsKey), ThemeMode.dark.name);

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(prefs.getString(themeModePrefsKey), ThemeMode.light.name);

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(prefs.getString(themeModePrefsKey), ThemeMode.system.name);
    },
  );

  testWidgets(
    'SettingsScreen shows session-only notice and unconfigured environment defaults',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Applies for this session (local storage unavailable).'),
        findsOneWidget,
      );
      expect(find.text('Local Mode (No Account)'), findsOneWidget);
      expect(find.text('Cloud Backend (Supabase)'), findsOneWidget);
      expect(
        find.text(
          'Not configured — pass SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY via --dart-define',
        ),
        findsOneWidget,
      );
      expect(find.text('Offline Storage (Drift / SQLite)'), findsOneWidget);
      expect(
        find.textContaining('Scheduled for Phase 5'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'SettingsScreen reflects configured cloud, signed-in account, and action slot',
    (WidgetTester tester) async {
      var actionTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsCloudConfiguredProvider.overrideWithValue(true),
            settingsApiConfiguredProvider.overrideWithValue(true),
            settingsAccountStatusProvider.overrideWithValue(
              const SettingsAccountStatus(
                isCloudConfigured: true,
                isSignedIn: true,
                displayName: 'Alex Rivera',
                email: 'alex@example.com',
              ),
            ),
            settingsAccountActionProvider.overrideWithValue(
              SettingsAccountAction(
                label: 'Sign out',
                onPressed: () {
                  actionTapped = true;
                },
              ),
            ),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Alex Rivera'), findsOneWidget);
      expect(find.text('alex@example.com'), findsOneWidget);
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Configured via runtime defines'), findsOneWidget);
      expect(find.text('Configured via SAVEBOX_API_BASE_URL'), findsOneWidget);

      await tester.ensureVisible(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(actionTapped, isTrue);
    },
  );

  testWidgets('SettingsScreen supports custom accountSlot widget override', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: SettingsScreen(
            accountSlot: Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Custom Auth Widget'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Custom Auth Widget'), findsOneWidget);
    expect(find.text('Local Mode (No Account)'), findsNothing);
  });
}
