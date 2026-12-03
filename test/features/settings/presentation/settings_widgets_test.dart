import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';
import 'package:savebox/features/settings/presentation/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SpySyncController extends SyncController {
  int syncCalls = 0;

  @override
  SyncStatus build() {
    return const SyncStatus(
      connectionState: SyncConnectionState.offline,
      isDatabaseReady: true,
      pendingOutboxCount: 1,
      cachedItemsCount: 4,
    );
  }

  @override
  Future<SyncStatus> syncNow() async {
    syncCalls++;
    state = const SyncStatus(
      connectionState: SyncConnectionState.synced,
      isDatabaseReady: true,
      pendingOutboxCount: 0,
      cachedItemsCount: 4,
    );
    return state;
  }
}

void main() {
  testWidgets(
    'SettingsScreen switches and persists ThemeMode on 360x640 at 1.4x text scale',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      SharedPreferences.setMockInitialValues(<String, Object>{
        themeModePrefsKey: ThemeMode.dark.name,
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final ProviderContainer container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) {
              return MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: ref.watch(themeModeProvider),
                home: const SettingsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(find.text('Preference is saved on this device.'), findsOneWidget);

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
    'AccountStatusCard renders signed-out configured cloud state on narrow screen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      var signInTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsCloudConfiguredProvider.overrideWithValue(true),
            settingsAccountActionProvider.overrideWithValue(
              SettingsAccountAction(
                label: 'Sign in',
                onPressed: () {
                  signInTapped = true;
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Signed Out'), findsOneWidget);
      expect(find.text('Local Vault'), findsOneWidget);

      await tester.ensureVisible(find.text('Sign in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(signInTapped, isTrue);
    },
  );

  testWidgets(
    'EnvironmentStatusCard displays Drift status and triggers Sync action',
    (WidgetTester tester) async {
      final _SpySyncController spyController = _SpySyncController();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncControllerProvider.overrideWith(() => spyController),
            settingsEnvironmentStatusProvider.overrideWithValue(
              const SettingsEnvironmentStatus(
                isCloudConfigured: true,
                isApiConfigured: true,
                isOfflineStorageReady: true,
                offlineStorageSummary:
                    'Active — 4 cached items, 1 pending sync',
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline Storage (Drift / SQLite)'), findsOneWidget);
      expect(
        find.text('Active — 4 cached items, 1 pending sync'),
        findsOneWidget,
      );
      expect(find.text('Sync'), findsOneWidget);

      await tester.ensureVisible(find.text('Sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync'));
      await tester.pumpAndSettle();

      expect(spyController.syncCalls, 1);
    },
  );
}
