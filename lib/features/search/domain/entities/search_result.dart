import 'package:flutter/foundation.dart';

import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';

/// Ranked search hit pairing a [SavedItem] with relevance metadata.
@immutable
class SearchResult {
  const SearchResult({
    required this.item,
    required this.mode,
    this.score = 0.0,
    this.matchedSnippet,
  });

  final SavedItem item;
  final SearchMode mode;

  /// Relevance rank (FTS score or vector similarity score).
  final double score;

  final String? matchedSnippet;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchResult &&
          runtimeType == other.runtimeType &&
          item == other.item &&
          mode == other.mode &&
          score == other.score &&
          matchedSnippet == other.matchedSnippet;

  @override
  int get hashCode => Object.hash(item, mode, score, matchedSnippet);
}
