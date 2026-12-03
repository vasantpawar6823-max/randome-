import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';

/// Sort options supported when querying the user's saved library.
enum LibrarySortOrder {
  newestFirst,
  oldestFirst,
  titleAscending,
}

/// Filter and pagination parameters for [LibraryRepository.fetchItems].
@immutable
class LibraryQuery {
  const LibraryQuery({
    this.platform,
    this.category,
    this.collectionId,
    this.favoritesOnly = false,
    this.includeArchived = false,
    this.sortOrder = LibrarySortOrder.newestFirst,
    this.limit = 50,
    this.offset = 0,
  });

  final SocialPlatform? platform;
  final String? category;
  final String? collectionId;
  final bool favoritesOnly;
  final bool includeArchived;
  final LibrarySortOrder sortOrder;
  final int limit;
  final int offset;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryQuery &&
          runtimeType == other.runtimeType &&
          platform == other.platform &&
          category == other.category &&
          collectionId == other.collectionId &&
          favoritesOnly == other.favoritesOnly &&
          includeArchived == other.includeArchived &&
          sortOrder == other.sortOrder &&
          limit == other.limit &&
          offset == other.offset;

  @override
  int get hashCode => Object.hash(
        platform,
        category,
        collectionId,
        favoritesOnly,
        includeArchived,
        sortOrder,
        limit,
        offset,
      );
}

/// Abstract repository contract for reading and mutating [SavedItem] records.
abstract interface class LibraryRepository {
  /// Fetches saved items matching [query].
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  });

  /// Fetches a single saved item by [id], or `null` if not found.
  Future<SavedItem?> fetchItemById(String id);

  /// Applies [patch] to the item identified by [id] and returns the updated item.
  Future<SavedItem> updateItem(String id, SavedItemPatch patch);

  /// Permanently deletes the saved item identified by [id].
  Future<void> deleteItem(String id);
}
