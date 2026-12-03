import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';

/// Abstract contract for user authentication and session observation.
abstract interface class AuthRepository {
  /// Returns `true` when the backing auth service is configured and usable.
  bool get isConfigured;

  /// Returns the currently signed-in user, if any.
  AuthUser? get currentUser;

  /// Emits updates whenever the active authentication session changes.
  Stream<AuthUser?> authStateChanges();

  /// Signs in an existing user with [email] and [password].
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  });

  /// Registers a new user with [email], [password], and optional [displayName].
  Future<AuthSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  });

  /// Signs out the current user session.
  Future<void> signOut();
}
