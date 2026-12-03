import 'package:flutter/foundation.dart';

/// Immutable authenticated user identity in SAVEBOX.
@immutable
class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    this.displayName,
    this.createdAt,
  });

  final String id;
  final String email;
  final String? displayName;
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          email == other.email &&
          displayName == other.displayName &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(id, email, displayName, createdAt);
}
