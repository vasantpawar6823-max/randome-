import 'package:savebox/features/collections/domain/entities/user_collection.dart';

/// Abstract repository contract for managing [UserCollection] records and item membership.
abstract interface class CollectionsRepository {
  /// Fetches all collections belonging to the current user.
  Future<List<UserCollection>> fetchCollections();

  /// Fetches a single collection by [id], or `null` if not found.
  Future<UserCollection?> fetchCollectionById(String id);

  /// Creates a new user collection.
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  });

  /// Updates an existing collection's metadata.
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  });

  /// Deletes the collection identified by [id].
  Future<void> deleteCollection(String id);

  /// Associates [itemId] with [collectionId].
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  });

  /// Removes [itemId] from [collectionId].
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  });

  /// Returns collection IDs currently containing [itemId].
  Future<List<String>> fetchItemCollectionIds(String itemId);
}
