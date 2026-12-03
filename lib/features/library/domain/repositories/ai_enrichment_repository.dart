import 'package:flutter/foundation.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

/// Result returned after server-side AI categorization, summarization, and embedding.
@immutable
class AiEnrichmentOutcome {
  const AiEnrichmentOutcome({
    required this.item,
    this.preservedUserFields = const <String>[],
  });

  final SavedItem item;
  final List<String> preservedUserFields;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiEnrichmentOutcome &&
          runtimeType == other.runtimeType &&
          item == other.item &&
          listEquals(preservedUserFields, other.preservedUserFields);

  @override
  int get hashCode =>
      Object.hash(item, Object.hashAll(preservedUserFields));
}

/// Contract for triggering server-side AI metadata enrichment on a [SavedItem].
abstract interface class AiEnrichmentRepository {
  /// Runs AI categorization, summary, hashtags, and embedding for [itemId].
  Future<AiEnrichmentOutcome> enrichItem(String itemId);
}
