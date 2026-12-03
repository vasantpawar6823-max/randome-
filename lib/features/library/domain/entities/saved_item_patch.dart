import 'package:flutter/foundation.dart';

/// Partial user update payload for a [SavedItem].
///
/// Tracks which metadata fields were touched so repositories can record them in
/// `edited_fields` and protect user edits from future AI re-enrichment.
@immutable
class SavedItemPatch {
  const SavedItemPatch({
    this.title,
    this.description,
    this.category,
    this.hashtags,
    this.userNotes,
    this.isFavorite,
    this.isArchived,
    this.clearDescription = false,
    this.clearCategory = false,
    this.clearUserNotes = false,
    this.editedFieldsOverride,
  });

  final String? title;
  final String? description;
  final String? category;
  final List<String>? hashtags;
  final String? userNotes;
  final bool? isFavorite;
  final bool? isArchived;
  final bool clearDescription;
  final bool clearCategory;
  final bool clearUserNotes;
  final Set<String>? editedFieldsOverride;

  /// Returns `true` when no fields are specified for modification.
  bool get isEmpty =>
      title == null &&
      description == null &&
      category == null &&
      hashtags == null &&
      userNotes == null &&
      isFavorite == null &&
      isArchived == null &&
      !clearDescription &&
      !clearCategory &&
      !clearUserNotes &&
      editedFieldsOverride == null;

  /// Returns the metadata field keys modified by this patch.
  Set<String> get touchedMetadataFields {
    if (editedFieldsOverride != null) {
      return editedFieldsOverride!;
    }
    return <String>{
      if (title != null) 'title',
      if (description != null || clearDescription) 'description',
      if (category != null || clearCategory) 'category',
      if (hashtags != null) 'hashtags',
      if (userNotes != null || clearUserNotes) 'user_notes',
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedItemPatch &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          description == other.description &&
          category == other.category &&
          listEquals(hashtags, other.hashtags) &&
          userNotes == other.userNotes &&
          isFavorite == other.isFavorite &&
          isArchived == other.isArchived &&
          clearDescription == other.clearDescription &&
          clearCategory == other.clearCategory &&
          clearUserNotes == other.clearUserNotes &&
          setEquals(editedFieldsOverride, other.editedFieldsOverride);

  @override
  int get hashCode => Object.hash(
        title,
        description,
        category,
        hashtags == null ? null : Object.hashAll(hashtags!),
        userNotes,
        isFavorite,
        isArchived,
        clearDescription,
        clearCategory,
        clearUserNotes,
        editedFieldsOverride == null
            ? null
            : Object.hashAllUnordered(editedFieldsOverride!),
      );
}
