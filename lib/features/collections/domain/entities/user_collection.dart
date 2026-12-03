import 'package:flutter/foundation.dart';

/// Domain entity representing a user-created collection in SAVEBOX.
@immutable
class UserCollection {
  const UserCollection({
    required this.id,
    required this.userId,
    required this.name,
    required this.createdAt,
    this.description,
    this.iconName,
    this.colorHex,
    this.itemCount = 0,
    this.updatedAt,
  });

  final String id;
  final String userId;
  final String name;
  final String? description;
  final String? iconName;
  final String? colorHex;
  final int itemCount;
  final DateTime createdAt;
  final DateTime? updatedAt;

  UserCollection copyWith({
    String? id,
    String? userId,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
    int? itemCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserCollection(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      description: description ?? this.description,
      iconName: iconName ?? this.iconName,
      colorHex: colorHex ?? this.colorHex,
      itemCount: itemCount ?? this.itemCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserCollection &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          userId == other.userId &&
          name == other.name &&
          description == other.description &&
          iconName == other.iconName &&
          colorHex == other.colorHex &&
          itemCount == other.itemCount &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        userId,
        name,
        description,
        iconName,
        colorHex,
        itemCount,
        createdAt,
        updatedAt,
      );
}
