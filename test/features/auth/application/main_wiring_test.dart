import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';
import 'package:savebox/features/settings/domain/entities/settings_status.dart';
import 'package:savebox/main.dart' as app_main;
import 'package:shared_preferences/shared_preferences.dart';

class _WiringFakeAuthRepository implements AuthRepository {
  _WiringFakeAuthRepository({AuthUser? initialUser})
      : _currentUser = initialUser;

  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;

  @override
  bool get isConfigured => true;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> authStateChanges() => _controller.stream;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final AuthUser user = AuthUser(id: 'u-1', email: email);
    _currentUser = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<AuthSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final AuthUser user = AuthUser(id: 'u-1', email: email);
    _currentUser = user;
    _controller.add(user);
    return AuthSignUpResult(user: user);
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  test('buildAppProviderOverrides wires SharedPreferences and live auth status into settings', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final _WiringFakeAuthRepository fakeRepo = _WiringFakeAuthRepository(
      initialUser: const AuthUser(
        id: 'u-1',
        email: 'alex@example.com',
        displayName: 'Alex',
      ),
    );
    addTearDown(fakeRepo.dispose);

    final ProviderContainer container = ProviderContainer(
      overrides: [
        ...app_main.buildAppProviderOverrides(sharedPreferences: prefs),
        cloudConfiguredProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(sharedPreferencesProvider), same(prefs));
    expect(container.read(isThemePersistedProvider), isTrue);

    final SettingsAccountStatus signedInStatus =
        container.read(settingsAccountStatusProvider);
    expect(signedInStatus.isCloudConfigured, isTrue);
    expect(signedInStatus.isSignedIn, isTrue);
    expect(signedInStatus.displayName, 'Alex');
    expect(signedInStatus.email, 'alex@example.com');

    final SettingsAccountAction? signOutAction =
        container.read(settingsAccountActionProvider);
    expect(signOutAction?.label, 'Sign Out');

    signOutAction!.onPressed();
    await Future<void>.delayed(Duration.zero);

    final SettingsAccountStatus signedOutStatus =
        container.read(settingsAccountStatusProvider);
    expect(signedOutStatus.isSignedIn, isFalse);
    expect(container.read(settingsAccountActionProvider)?.label, 'Sign In');
  });
}
