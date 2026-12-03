import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';

/// Canonical domain entity representing a saved content item in SAVEBOX.
@immutable
class SavedItem {
  const SavedItem({
    required this.id,
    required this.userId,
    required this.sourceUrl,
    required this.platform,
    required this.title,
    required this.savedAt,
    this.canonicalUrl,
    this.canonicalUrlHash,
    this.description,
    this.authorName,
    this.authorHandle,
    this.thumbnailUrl,
    this.category,
    this.aiCategory,
    this.aiSummary,
    this.hashtags = const <String>[],
    this.userNotes,
    this.editedFields = const <String>{},
    this.isFavorite = false,
    this.isArchived = false,
    this.isOfflineAvailable = false,
    this.updatedAt,
  });

  final String id;
  final String userId;
  final String sourceUrl;
  final String? canonicalUrl;
  final String? canonicalUrlHash;
  final SocialPlatform platform;
  final String title;
  final String? description;
  final String? authorName;
  final String? authorHandle;
  final String? thumbnailUrl;
  final String? category;
  final String? aiCategory;
  final String? aiSummary;
  final List<String> hashtags;
  final String? userNotes;

  /// Field keys modified by the user so AI enrichment preserves user edits.
  final Set<String> editedFields;

  final bool isFavorite;
  final bool isArchived;
  final bool isOfflineAvailable;
  final DateTime savedAt;
  final DateTime? updatedAt;

  /// Returns `true` when [fieldName] was explicitly edited by the user.
  bool isFieldEdited(String fieldName) => editedFields.contains(fieldName);

  SavedItem copyWith({
    String? id,
    String? userId,
    String? sourceUrl,
    String? canonicalUrl,
    String? canonicalUrlHash,
    SocialPlatform? platform,
    String? title,
    String? description,
    String? authorName,
    String? authorHandle,
    String? thumbnailUrl,
    String? category,
    String? aiCategory,
    String? aiSummary,
    List<String>? hashtags,
    String? userNotes,
    Set<String>? editedFields,
    bool? isFavorite,
    bool? isArchived,
    bool? isOfflineAvailable,
    DateTime? savedAt,
    DateTime? updatedAt,
  }) {
    return SavedItem(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      canonicalUrl: canonicalUrl ?? this.canonicalUrl,
      canonicalUrlHash: canonicalUrlHash ?? this.canonicalUrlHash,
      platform: platform ?? this.platform,
      title: title ?? this.title,
      description: description ?? this.description,
      authorName: authorName ?? this.authorName,
      authorHandle: authorHandle ?? this.authorHandle,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      category: category ?? this.category,
      aiCategory: aiCategory ?? this.aiCategory,
      aiSummary: aiSummary ?? this.aiSummary,
      hashtags: hashtags ?? this.hashtags,
      userNotes: userNotes ?? this.userNotes,
      editedFields: editedFields ?? this.editedFields,
      isFavorite: isFavorite ?? this.isFavorite,
      isArchived: isArchived ?? this.isArchived,
      isOfflineAvailable: isOfflineAvailable ?? this.isOfflineAvailable,
      savedAt: savedAt ?? this.savedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          userId == other.userId &&
          sourceUrl == other.sourceUrl &&
          canonicalUrl == other.canonicalUrl &&
          canonicalUrlHash == other.canonicalUrlHash &&
          platform == other.platform &&
          title == other.title &&
          description == other.description &&
          authorName == other.authorName &&
          authorHandle == other.authorHandle &&
          thumbnailUrl == other.thumbnailUrl &&
          category == other.category &&
          aiCategory == other.aiCategory &&
          aiSummary == other.aiSummary &&
          listEquals(hashtags, other.hashtags) &&
          userNotes == other.userNotes &&
          setEquals(editedFields, other.editedFields) &&
          isFavorite == other.isFavorite &&
          isArchived == other.isArchived &&
          isOfflineAvailable == other.isOfflineAvailable &&
          savedAt == other.savedAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        id,
        userId,
        sourceUrl,
        canonicalUrl,
        canonicalUrlHash,
        platform,
        title,
        description,
        authorName,
        authorHandle,
        thumbnailUrl,
        category,
        aiCategory,
        aiSummary,
        Object.hashAll(hashtags),
        userNotes,
        Object.hashAllUnordered(editedFields),
        isFavorite,
        isArchived,
        isOfflineAvailable,
        savedAt,
        updatedAt,
      ]);
}
