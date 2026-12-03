import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

/// Thrown when an auth operation is attempted without configured cloud credentials.
class AuthConfigurationException implements Exception {
  const AuthConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when an authentication request fails with a user-facing reason.
class AuthFailureException implements Exception {
  const AuthFailureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Supabase-backed [AuthRepository] that fails honestly when unconfigured.
class SupabaseAuthRepository implements AuthRepository {
  const SupabaseAuthRepository(this._client);

  final SupabaseClient? _client;

  @override
  bool get isConfigured => _client != null;

  @override
  AuthUser? get currentUser {
    final User? user = _client?.auth.currentUser;
    return user == null ? null : _mapUser(user);
  }

  @override
  Stream<AuthUser?> authStateChanges() {
    final SupabaseClient? client = _client;
    if (client == null) {
      return const Stream<AuthUser?>.empty();
    }
    return client.auth.onAuthStateChange.map((AuthState state) {
      final User? user = state.session?.user;
      return user == null ? null : _mapUser(user);
    });
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final SupabaseClient client = _requireClient();
    try {
      final AuthResponse response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final User? user = response.user;
      if (user == null || response.session == null) {
        throw const AuthFailureException(
          'Sign in failed. Please check your credentials and try again.',
        );
      }
      return _mapUser(user);
    } on AuthException catch (error) {
      throw AuthFailureException(error.message);
    }
  }

  @override
  Future<AuthSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final SupabaseClient client = _requireClient();
    final String? trimmedName = displayName?.trim();
    try {
      final AuthResponse response = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: trimmedName != null && trimmedName.isNotEmpty
            ? <String, dynamic>{'display_name': trimmedName}
            : null,
      );
      final User? user = response.user;
      return AuthSignUpResult(
        user: user == null ? null : _mapUser(user),
        requiresEmailConfirmation: response.session == null,
      );
    } on AuthException catch (error) {
      throw AuthFailureException(error.message);
    }
  }

  @override
  Future<void> signOut() async {
    final SupabaseClient? client = _client;
    if (client == null) {
      return;
    }
    try {
      await client.auth.signOut();
    } on AuthException catch (error) {
      throw AuthFailureException(error.message);
    }
  }

  SupabaseClient _requireClient() {
    final SupabaseClient? client = _client;
    if (client == null) {
      throw const AuthConfigurationException(
        'Cloud authentication is not configured in this build.',
      );
    }
    return client;
  }

  AuthUser _mapUser(User user) {
    final Map<String, dynamic>? metadata = user.userMetadata;
    final Object? rawDisplayName =
        metadata?['display_name'] ?? metadata?['full_name'];
    final String? displayName =
        rawDisplayName is String && rawDisplayName.trim().isNotEmpty
            ? rawDisplayName.trim()
            : null;
    return AuthUser(
      id: user.id,
      email: user.email ?? '',
      displayName: displayName,
      createdAt: DateTime.tryParse(user.createdAt),
    );
  }
}
