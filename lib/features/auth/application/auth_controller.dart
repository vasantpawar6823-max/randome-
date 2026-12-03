import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Active form mode on the authentication screen.
enum AuthFormMode {
  signIn,
  signUp,
}

/// UI submission state managed by [AuthController].
@immutable
class AuthControllerState {
  const AuthControllerState({
    this.mode = AuthFormMode.signIn,
    this.isSubmitting = false,
    this.errorMessage,
    this.infoMessage,
  });

  final AuthFormMode mode;
  final bool isSubmitting;
  final String? errorMessage;
  final String? infoMessage;

  AuthControllerState copyWith({
    AuthFormMode? mode,
    bool? isSubmitting,
    String? errorMessage,
    String? infoMessage,
    bool clearError = false,
    bool clearInfo = false,
  }) {
    return AuthControllerState(
      mode: mode ?? this.mode,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthControllerState &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          isSubmitting == other.isSubmitting &&
          errorMessage == other.errorMessage &&
          infoMessage == other.infoMessage;

  @override
  int get hashCode =>
      Object.hash(mode, isSubmitting, errorMessage, infoMessage);
}

/// Provides the active [AuthRepository] backed by the nullable Supabase client.
final authRepositoryProvider = Provider<AuthRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return SupabaseAuthRepository(client);
});

/// Observes authentication availability and the active user session.
class AuthSessionNotifier extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() {
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthRepository repository = ref.watch(authRepositoryProvider);

    if (!isCloudConfigured || !repository.isConfigured) {
      return const AuthSessionState.unconfigured();
    }

    final StreamSubscription<AuthUser?> subscription =
        repository.authStateChanges().listen(
      (AuthUser? user) {
        state = user == null
            ? const AuthSessionState.unauthenticated()
            : AuthSessionState.authenticated(user);
      },
      onError: (Object error, StackTrace stackTrace) {
        // Keep current session state rather than crashing on transient stream errors.
      },
    );
    ref.onDispose(subscription.cancel);

    final AuthUser? initialUser = repository.currentUser;
    return initialUser == null
        ? const AuthSessionState.unauthenticated()
        : AuthSessionState.authenticated(initialUser);
  }
}

/// Exposes the reactive [AuthSessionState] across the application and router.
final authSessionStateProvider =
    NotifierProvider<AuthSessionNotifier, AuthSessionState>(
  AuthSessionNotifier.new,
);

/// Manages Sign In / Sign Up form submission, validation feedback, and sign out.
class AuthController extends Notifier<AuthControllerState> {
  @override
  AuthControllerState build() => const AuthControllerState();

  /// Switches between [AuthFormMode.signIn] and [AuthFormMode.signUp].
  void setMode(AuthFormMode mode) {
    if (state.mode == mode) {
      return;
    }
    state = state.copyWith(
      mode: mode,
      clearError: true,
      clearInfo: true,
    );
  }

  /// Clears transient error and informational messages.
  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  /// Submits credentials according to the active [AuthFormMode].
  ///
  /// Returns `true` when the request completes without error.
  Future<bool> submit({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final bool isCloudConfigured = ref.read(cloudConfiguredProvider);
    final AuthRepository repository = ref.read(authRepositoryProvider);

    if (!isCloudConfigured || !repository.isConfigured) {
      state = state.copyWith(
        errorMessage:
            'Cloud authentication is not configured. Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY to sign in.',
        clearInfo: true,
      );
      return false;
    }

    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      if (state.mode == AuthFormMode.signIn) {
        await repository.signInWithEmail(
          email: email,
          password: password,
        );
        if (!ref.mounted) return true;
        state = state.copyWith(isSubmitting: false);
        return true;
      }

      final AuthSignUpResult result = await repository.signUpWithEmail(
        email: email,
        password: password,
        displayName: displayName,
      );
      if (!ref.mounted) return true;

      if (result.requiresEmailConfirmation) {
        state = state.copyWith(
          isSubmitting: false,
          mode: AuthFormMode.signIn,
          infoMessage:
              'Account created. Check your email to confirm your address before signing in.',
        );
      } else {
        state = state.copyWith(isSubmitting: false);
      }
      return true;
    } on AuthConfigurationException catch (error) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: error.message,
      );
      return false;
    } on AuthFailureException catch (error) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: error.message,
      );
      return false;
    } catch (_) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Authentication failed unexpectedly. Please try again.',
      );
      return false;
    }
  }

  /// Signs out the active user session.
  Future<void> signOut() async {
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      await ref.read(authRepositoryProvider).signOut();
      if (!ref.mounted) return;
      state = state.copyWith(isSubmitting: false);
    } on AuthFailureException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: error.message,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Unable to sign out right now. Please try again.',
      );
    }
  }
}

/// Provides [AuthController] to the authentication presentation layer.
final authControllerProvider =
    NotifierProvider<AuthController, AuthControllerState>(
  AuthController.new,
);
