import 'package:flutter/foundation.dart';

/// Immutable domain summary of a user-created collection shown on the dashboard.
@immutable
class CollectionSummary {
  const CollectionSummary({
    required this.id,
    required this.name,
    required this.itemCount,
    this.description,
  });

  final String id;
  final String name;
  final int itemCount;
  final String? description;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollectionSummary &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          itemCount == other.itemCount &&
          description == other.description;

  @override
  int get hashCode => Object.hash(id, name, itemCount, description);
}
