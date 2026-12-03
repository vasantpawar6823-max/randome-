import 'package:flutter/foundation.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown when a collections mutation is attempted without cloud configuration.
class CollectionsConfigurationException implements Exception {
  const CollectionsConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when a collections request fails with an actionable user-facing message.
class CollectionsFailureException implements Exception {
  const CollectionsFailureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Supabase-backed [CollectionsRepository] operating on `collections` and `collection_items`.
class SupabaseCollectionsRepository implements CollectionsRepository {
  const SupabaseCollectionsRepository(this._client);

  final SupabaseClient? _client;

  static const String _collectionsSelect = '*, collection_items(count)';

  /// Whether a configured [SupabaseClient] is available.
  bool get isConfigured => _client != null;

  @override
  Future<List<UserCollection>> fetchCollections() async {
    final SupabaseClient? client = _client;
    if (client == null || client.auth.currentUser == null) {
      return const <UserCollection>[];
    }

    try {
      final List<Map<String, dynamic>> rows = await client
          .from('collections')
          .select(_collectionsSelect)
          .order('name', ascending: true);
      return rows.map(mapCollectionRow).toList();
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<UserCollection?> fetchCollectionById(String id) async {
    final SupabaseClient? client = _client;
    if (client == null || client.auth.currentUser == null) {
      return null;
    }

    try {
      final Map<String, dynamic>? row = await client
          .from('collections')
          .select(_collectionsSelect)
          .eq('id', id)
          .maybeSingle();
      return row == null ? null : mapCollectionRow(row);
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final SupabaseClient client = _requireClient();
    final String userId = _requireUserId(client);
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const CollectionsFailureException('Collection name cannot be empty.');
    }

    final Map<String, dynamic> payload = <String, dynamic>{
      'user_id': userId,
      'name': trimmedName,
      if (_normalizeOptionalText(description) != null)
        'description': _normalizeOptionalText(description),
      if (_normalizeOptionalText(iconName) != null)
        'icon_name': _normalizeOptionalText(iconName),
      if (_normalizeOptionalText(colorHex) != null)
        'color_hex': _normalizeOptionalText(colorHex),
    };

    try {
      final Map<String, dynamic> row = await client
          .from('collections')
          .insert(payload)
          .select(_collectionsSelect)
          .single();
      return mapCollectionRow(row);
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw CollectionsFailureException(
          'A collection named "$trimmedName" already exists.',
        );
      }
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final SupabaseClient client = _requireClient();
    _requireUserId(client);

    final Map<String, dynamic> payload = <String, dynamic>{};
    if (name != null) {
      final String trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        throw const CollectionsFailureException(
          'Collection name cannot be empty.',
        );
      }
      payload['name'] = trimmedName;
    }
    if (description != null) {
      payload['description'] = _normalizeOptionalText(description);
    }
    if (iconName != null) {
      payload['icon_name'] = _normalizeOptionalText(iconName);
    }
    if (colorHex != null) {
      payload['color_hex'] = _normalizeOptionalText(colorHex);
    }

    if (payload.isEmpty) {
      final UserCollection? existing = await fetchCollectionById(id);
      if (existing == null) {
        throw const CollectionsFailureException('Collection not found.');
      }
      return existing;
    }

    try {
      final Map<String, dynamic>? row = await client
          .from('collections')
          .update(payload)
          .eq('id', id)
          .select(_collectionsSelect)
          .maybeSingle();
      if (row == null) {
        throw const CollectionsFailureException('Collection not found.');
      }
      return mapCollectionRow(row);
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        final String attemptedName = (name ?? '').trim();
        throw CollectionsFailureException(
          'A collection named "$attemptedName" already exists.',
        );
      }
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<void> deleteCollection(String id) async {
    final SupabaseClient client = _requireClient();
    _requireUserId(client);

    try {
      await client.from('collections').delete().eq('id', id);
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) async {
    final SupabaseClient client = _requireClient();
    final String userId = _requireUserId(client);

    try {
      await client.from('collection_items').upsert(
        <String, dynamic>{
          'collection_id': collectionId,
          'item_id': itemId,
          'user_id': userId,
        },
        onConflict: 'collection_id,item_id',
      );
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {
    final SupabaseClient client = _requireClient();
    _requireUserId(client);

    try {
      await client
          .from('collection_items')
          .delete()
          .eq('collection_id', collectionId)
          .eq('item_id', itemId);
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async {
    final SupabaseClient? client = _client;
    if (client == null || client.auth.currentUser == null) {
      return const <String>[];
    }

    try {
      final List<Map<String, dynamic>> rows = await client
          .from('collection_items')
          .select('collection_id')
          .eq('item_id', itemId);
      return rows
          .map((Map<String, dynamic> row) => row['collection_id'])
          .whereType<String>()
          .toList();
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  /// Fetches non-deleted [SavedItem] records belonging to [collectionId].
  Future<List<SavedItem>> fetchCollectionItems(String collectionId) async {
    final SupabaseClient? client = _client;
    if (client == null || client.auth.currentUser == null) {
      return const <SavedItem>[];
    }

    try {
      final List<Map<String, dynamic>> rows = await client
          .from('collection_items')
          .select('added_at, saved_items!inner(*)')
          .eq('collection_id', collectionId)
          .isFilter('saved_items.deleted_at', null)
          .order('added_at', ascending: false);

      final List<SavedItem> items = <SavedItem>[];
      for (final Map<String, dynamic> row in rows) {
        final Object? nestedItem = row['saved_items'];
        if (nestedItem is Map<String, dynamic>) {
          items.add(mapSavedItemRow(nestedItem));
        } else if (nestedItem is Map) {
          items.add(mapSavedItemRow(Map<String, dynamic>.from(nestedItem)));
        }
      }
      return items;
    } on PostgrestException catch (error) {
      throw CollectionsFailureException(error.message);
    }
  }

  SupabaseClient _requireClient() {
    final SupabaseClient? client = _client;
    if (client == null) {
      throw const CollectionsConfigurationException(
        'Cloud collections require Supabase configuration (SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY).',
      );
    }
    return client;
  }

  String _requireUserId(SupabaseClient client) {
    final String? userId = client.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) {
      throw const CollectionsFailureException(
        'Sign in to create or manage collections.',
      );
    }
    return userId;
  }

  static String? _normalizeOptionalText(String? value) {
    if (value == null) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Maps a Supabase `collections` row (with optional `collection_items(count)`) to [UserCollection].
  @visibleForTesting
  static UserCollection mapCollectionRow(Map<String, dynamic> row) {
    return UserCollection(
      id: (row['id'] as String?) ?? '',
      userId: (row['user_id'] as String?) ?? '',
      name: (row['name'] as String?) ?? '',
      description: row['description'] as String?,
      iconName: row['icon_name'] as String?,
      colorHex: row['color_hex'] as String?,
      itemCount: _extractItemCount(row),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: row['updated_at'] == null
          ? null
          : DateTime.tryParse(row['updated_at'].toString()),
    );
  }

  /// Maps a Supabase `saved_items` row to [SavedItem].
  @visibleForTesting
  static SavedItem mapSavedItemRow(Map<String, dynamic> row) {
    return SavedItem(
      id: (row['id'] as String?) ?? '',
      userId: (row['user_id'] as String?) ?? '',
      sourceUrl: (row['source_url'] as String?) ?? '',
      canonicalUrl: row['canonical_url'] as String?,
      canonicalUrlHash: row['canonical_url_hash'] as String?,
      platform: SocialPlatform.fromId(row['platform'] as String?),
      title: (row['title'] as String?) ?? '',
      description: row['description'] as String?,
      authorName: row['author_name'] as String?,
      authorHandle: row['author_handle'] as String?,
      thumbnailUrl: row['thumbnail_url'] as String?,
      category: row['category'] as String?,
      aiCategory: row['ai_category'] as String?,
      aiSummary: row['ai_summary'] as String?,
      hashtags: _parseStringList(row['hashtags']),
      userNotes: row['user_notes'] as String?,
      editedFields: _parseEditedFields(row['edited_fields']),
      isFavorite: row['is_favorite'] as bool? ?? false,
      isArchived: row['is_archived'] as bool? ?? false,
      isOfflineAvailable: row['is_offline_available'] as bool? ?? false,
      savedAt: DateTime.tryParse(row['saved_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: row['updated_at'] == null
          ? null
          : DateTime.tryParse(row['updated_at'].toString()),
    );
  }

  static int _extractItemCount(Map<String, dynamic> row) {
    final Object? directCount = row['item_count'];
    if (directCount is num) {
      return directCount.toInt();
    }
    final Object? aggregate = row['collection_items'];
    if (aggregate is List && aggregate.isNotEmpty) {
      final Object? first = aggregate.first;
      if (first is Map && first['count'] is num) {
        return (first['count'] as num).toInt();
      }
    } else if (aggregate is Map && aggregate['count'] is num) {
      return (aggregate['count'] as num).toInt();
    }
    return 0;
  }

  static List<String> _parseStringList(Object? raw) {
    if (raw is! Iterable<Object?>) {
      return const <String>[];
    }
    return raw
        .whereType<String>()
        .map((String value) => value.trim())
        .where((String value) => value.isNotEmpty)
        .toList();
  }

  static Set<String> _parseEditedFields(Object? raw) {
    if (raw is Map) {
      final Set<String> fields = <String>{};
      for (final MapEntry<Object?, Object?> entry in raw.entries) {
        if (entry.key is String && entry.value == true) {
          fields.add(entry.key as String);
        }
      }
      return fields;
    }
    if (raw is Iterable<Object?>) {
      return raw.whereType<String>().toSet();
    }
    return const <String>{};
  }
}
