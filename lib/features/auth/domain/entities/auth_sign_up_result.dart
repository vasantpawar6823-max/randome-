import 'package:flutter/foundation.dart';

import 'package:savebox/features/auth/domain/entities/auth_user.dart';

/// Outcome returned by email/password registration.
@immutable
class AuthSignUpResult {
  const AuthSignUpResult({
    this.user,
    this.requiresEmailConfirmation = false,
  });

  final AuthUser? user;
  final bool requiresEmailConfirmation;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthSignUpResult &&
          runtimeType == other.runtimeType &&
          user == other.user &&
          requiresEmailConfirmation == other.requiresEmailConfirmation;

  @override
  int get hashCode => Object.hash(user, requiresEmailConfirmation);
}
