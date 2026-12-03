import 'package:flutter/foundation.dart';

import 'package:savebox/features/auth/domain/entities/auth_user.dart';

/// Authentication availability and session status across the app.
enum AuthStatus {
  unconfigured,
  unauthenticated,
  authenticated,
}

/// Immutable representation of the current authentication session state.
@immutable
class AuthSessionState {
  const AuthSessionState({
    required this.status,
    this.user,
  });

  const AuthSessionState.unconfigured()
      : status = AuthStatus.unconfigured,
        user = null;

  const AuthSessionState.unauthenticated()
      : status = AuthStatus.unauthenticated,
        user = null;

  const AuthSessionState.authenticated(AuthUser this.user)
      : status = AuthStatus.authenticated;

  final AuthStatus status;
  final AuthUser? user;

  bool get isConfigured => status != AuthStatus.unconfigured;
  bool get isAuthenticated =>
      status == AuthStatus.authenticated && user != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthSessionState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          user == other.user;

  @override
  int get hashCode => Object.hash(status, user);
}
