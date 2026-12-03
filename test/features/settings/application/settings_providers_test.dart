import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';

void main() {
  group('Settings providers', () {
    test('default account and environment status reflect unconfigured build', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final SettingsAccountStatus account = container.read(
        settingsAccountStatusProvider,
      );
      final SettingsEnvironmentStatus env = container.read(
        settingsEnvironmentStatusProvider,
      );

      expect(account.isCloudConfigured, isFalse);
      expect(account.isSignedIn, isFalse);
      expect(env.isCloudConfigured, isFalse);
      expect(env.isOfflineStorageReady, isFalse);
      expect(env.offlineStorageSummary, contains('Phase 5'));
    });

    test('settingsAccountStatusProvider reacts to settingsCloudConfiguredProvider', () {
      final ProviderContainer container = ProviderContainer(
        overrides: [settingsCloudConfiguredProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);

      final SettingsAccountStatus account = container.read(
        settingsAccountStatusProvider,
      );
      final SettingsEnvironmentStatus env = container.read(
        settingsEnvironmentStatusProvider,
      );

      expect(account.isCloudConfigured, isTrue);
      expect(account.isSignedIn, isFalse);
      expect(env.isCloudConfigured, isTrue);
    });

    test('SettingsAccountStatus and SettingsEnvironmentStatus implement value equality', () {
      const a1 = SettingsAccountStatus(
        isCloudConfigured: true,
        isSignedIn: true,
        displayName: 'Sam',
        email: 'sam@example.com',
      );
      const a2 = SettingsAccountStatus(
        isCloudConfigured: true,
        isSignedIn: true,
        displayName: 'Sam',
        email: 'sam@example.com',
      );
      const e1 = SettingsEnvironmentStatus(
        isCloudConfigured: false,
        isApiConfigured: false,
        isOfflineStorageReady: false,
        offlineStorageSummary: 'Scheduled for Phase 5',
      );
      const e2 = SettingsEnvironmentStatus(
        isCloudConfigured: false,
        isApiConfigured: false,
        isOfflineStorageReady: false,
        offlineStorageSummary: 'Scheduled for Phase 5',
      );

      expect(a1, equals(a2));
      expect(a1.hashCode, equals(a2.hashCode));
      expect(e1, equals(e2));
      expect(e1.hashCode, equals(e2.hashCode));
    });
  });
}
