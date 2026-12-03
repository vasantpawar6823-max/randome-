import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';

/// Immutable search query parameters for keyword FTS or semantic retrieval.
@immutable
class SearchQuery {
  const SearchQuery({
    required this.text,
    this.mode = SearchMode.keyword,
    this.platform,
    this.category,
    this.collectionId,
    this.limit = 25,
    this.offset = 0,
  });

  final String text;
  final SearchMode mode;
  final SocialPlatform? platform;
  final String? category;
  final String? collectionId;
  final int limit;
  final int offset;

  /// Returns `true` when no search text or structured filter is supplied.
  bool get isEmpty =>
      text.trim().isEmpty &&
      platform == null &&
      category == null &&
      collectionId == null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchQuery &&
          runtimeType == other.runtimeType &&
          text == other.text &&
          mode == other.mode &&
          platform == other.platform &&
          category == other.category &&
          collectionId == other.collectionId &&
          limit == other.limit &&
          offset == other.offset;

  @override
  int get hashCode => Object.hash(
        text,
        mode,
        platform,
        category,
        collectionId,
        limit,
        offset,
      );
}
