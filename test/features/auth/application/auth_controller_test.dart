import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({
    this.configured = true,
    this.requireEmailConfirmationOnSignUp = false,
  });

  final bool configured;
  final bool requireEmailConfirmationOnSignUp;
  Exception? errorToThrow;

  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;

  @override
  bool get isConfigured => configured;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> authStateChanges() => _controller.stream;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    final AuthUser user = AuthUser(
      id: 'user-1',
      email: email.trim(),
    );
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
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    final AuthUser user = AuthUser(
      id: 'user-2',
      email: email.trim(),
      displayName: displayName?.trim().isEmpty ?? true ? null : displayName!.trim(),
    );
    if (!requireEmailConfirmationOnSignUp) {
      _currentUser = user;
      _controller.add(user);
    }
    return AuthSignUpResult(
      user: user,
      requiresEmailConfirmation: requireEmailConfirmationOnSignUp,
    );
  }

  @override
  Future<void> signOut() async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    _currentUser = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  group('AuthController and AuthSessionNotifier', () {
    test('reports unconfigured when cloud config is absent', () async {
      final _FakeAuthRepository fakeRepo = _FakeAuthRepository(configured: false);
      addTearDown(fakeRepo.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(authSessionStateProvider),
        const AuthSessionState.unconfigured(),
      );

      final bool success =
          await container.read(authControllerProvider.notifier).submit(
                email: 'alex@example.com',
                password: 'password123',
              );

      expect(success, isFalse);
      expect(
        container.read(authControllerProvider).errorMessage,
        contains('not configured'),
      );
    });

    test('signs in, updates reactive session state, and signs out', () async {
      final _FakeAuthRepository fakeRepo = _FakeAuthRepository();
      addTearDown(fakeRepo.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(authSessionStateProvider),
        const AuthSessionState.unauthenticated(),
      );

      final bool signedIn =
          await container.read(authControllerProvider.notifier).submit(
                email: 'alex@example.com',
                password: 'password123',
              );

      expect(signedIn, isTrue);
      await Future<void>.delayed(Duration.zero);

      final AuthSessionState authedState =
          container.read(authSessionStateProvider);
      expect(authedState.isAuthenticated, isTrue);
      expect(authedState.user?.email, 'alex@example.com');

      await container.read(authControllerProvider.notifier).signOut();
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authSessionStateProvider),
        const AuthSessionState.unauthenticated(),
      );
    });

    test('handles email confirmation on sign up and surfaces auth failures', () async {
      final _FakeAuthRepository fakeRepo = _FakeAuthRepository(
        requireEmailConfirmationOnSignUp: true,
      );
      addTearDown(fakeRepo.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final AuthController controller =
          container.read(authControllerProvider.notifier);
      controller.setMode(AuthFormMode.signUp);
      expect(container.read(authControllerProvider).mode, AuthFormMode.signUp);

      final bool ok = await controller.submit(
        email: 'new@example.com',
        password: 'password123',
        displayName: 'New User',
      );
      expect(ok, isTrue);
      expect(container.read(authControllerProvider).mode, AuthFormMode.signIn);
      expect(
        container.read(authControllerProvider).infoMessage,
        contains('Check your email'),
      );

      fakeRepo.errorToThrow = const AuthFailureException('Invalid login credentials');
      final bool failed = await controller.submit(
        email: 'new@example.com',
        password: 'wrong',
      );
      expect(failed, isFalse);
      expect(
        container.read(authControllerProvider).errorMessage,
        'Invalid login credentials',
      );
    });
  });
}
