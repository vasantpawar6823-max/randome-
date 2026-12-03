import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';

/// Immutable domain summary of a saved content item shown on the dashboard.
@immutable
class SavedItemSummary {
  const SavedItemSummary({
    required this.id,
    required this.title,
    required this.sourceUrl,
    required this.platform,
    required this.savedAt,
    this.category,
    this.hashtags = const <String>[],
    this.thumbnailUrl,
    this.isOfflineAvailable = false,
  });

  final String id;
  final String title;
  final String sourceUrl;
  final SocialPlatform platform;
  final DateTime savedAt;
  final String? category;
  final List<String> hashtags;
  final String? thumbnailUrl;
  final bool isOfflineAvailable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedItemSummary &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          sourceUrl == other.sourceUrl &&
          platform == other.platform &&
          savedAt == other.savedAt &&
          category == other.category &&
          listEquals(hashtags, other.hashtags) &&
          thumbnailUrl == other.thumbnailUrl &&
          isOfflineAvailable == other.isOfflineAvailable;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        sourceUrl,
        platform,
        savedAt,
        category,
        Object.hashAll(hashtags),
        thumbnailUrl,
        isOfflineAvailable,
      );
}
