import 'package:flutter/foundation.dart';

import 'package:savebox/features/library/domain/entities/saved_item.dart';

/// Result returned after ingesting a shared URL through the saving engine.
@immutable
class SaveIngestResult {
  const SaveIngestResult({
    required this.item,
    required this.isDuplicate,
    required this.extractionStatus,
  });

  final SavedItem item;
  final bool isDuplicate;
  final String extractionStatus;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SaveIngestResult &&
          runtimeType == other.runtimeType &&
          item == other.item &&
          isDuplicate == other.isDuplicate &&
          extractionStatus == other.extractionStatus;

  @override
  int get hashCode => Object.hash(item, isDuplicate, extractionStatus);
}
