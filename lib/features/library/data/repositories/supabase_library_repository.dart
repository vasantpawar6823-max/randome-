import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown when a library mutation is attempted without configured cloud credentials.
class LibraryConfigurationException implements Exception {
  const LibraryConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when a library read or mutation fails against the cloud backend.
class LibraryFailureException implements Exception {
  const LibraryFailureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Supabase-backed [LibraryRepository] operating on `public.saved_items`.
///
/// Returns empty results for reads and throws [LibraryConfigurationException] on
/// mutations when [_client] is `null`, never fabricating mock data.
class SupabaseLibraryRepository implements LibraryRepository {
  const SupabaseLibraryRepository(this._client);

  final SupabaseClient? _client;

  /// Whether a live [SupabaseClient] is available to this repository.
  bool get isConfigured => _client != null;

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    final SupabaseClient? client = _client;
    if (client == null) {
      return const <SavedItem>[];
    }

    try {
      List<String>? collectionItemIds;
      if (query.collectionId != null) {
        final List<Map<String, dynamic>> membershipRows = await client
            .from('collection_items')
            .select('item_id')
            .eq('collection_id', query.collectionId!);
        collectionItemIds = membershipRows
            .map((Map<String, dynamic> row) => row['item_id'])
            .whereType<String>()
            .toList();
        if (collectionItemIds.isEmpty) {
          return const <SavedItem>[];
        }
      }

      PostgrestFilterBuilder<PostgrestList> filter =
          client.from('saved_items').select().isFilter('deleted_at', null);

      if (query.platform != null) {
        filter = filter.eq('platform', query.platform!.id);
      }
      if (query.category != null && query.category!.trim().isNotEmpty) {
        filter = filter.eq('category', query.category!.trim());
      }
      if (query.favoritesOnly) {
        filter = filter.eq('is_favorite', true);
      }
      if (!query.includeArchived) {
        filter = filter.eq('is_archived', false);
      }
      if (collectionItemIds != null) {
        filter = filter.inFilter('id', collectionItemIds);
      }

      final PostgrestTransformBuilder<PostgrestList> ordered =
          switch (query.sortOrder) {
        LibrarySortOrder.newestFirst =>
          filter.order('saved_at', ascending: false),
        LibrarySortOrder.oldestFirst =>
          filter.order('saved_at', ascending: true),
        LibrarySortOrder.titleAscending =>
          filter.order('title', ascending: true),
      };

      final List<Map<String, dynamic>> rows = query.limit > 0
          ? await ordered.range(query.offset, query.offset + query.limit - 1)
          : await ordered;
      return rows.map(mapRow).toList();
    } on PostgrestException catch (error) {
      throw LibraryFailureException(error.message);
    }
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async {
    final SupabaseClient? client = _client;
    if (client == null) {
      return null;
    }

    try {
      final Map<String, dynamic>? row = await client
          .from('saved_items')
          .select()
          .eq('id', id)
          .isFilter('deleted_at', null)
          .maybeSingle();
      return row == null ? null : mapRow(row);
    } on PostgrestException catch (error) {
      throw LibraryFailureException(error.message);
    }
  }

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) async {
    final SupabaseClient client = _requireClient();

    try {
      if (patch.isEmpty) {
        final SavedItem? current = await fetchItemById(id);
        if (current == null) {
          throw const LibraryFailureException('Saved item was not found.');
        }
        return current;
      }

      Set<String> existingEditedFields = const <String>{};
      if (patch.touchedMetadataFields.isNotEmpty &&
          patch.editedFieldsOverride == null) {
        final Map<String, dynamic>? existingRow = await client
            .from('saved_items')
            .select('edited_fields')
            .eq('id', id)
            .isFilter('deleted_at', null)
            .maybeSingle();
        if (existingRow == null) {
          throw const LibraryFailureException('Saved item was not found.');
        }
        existingEditedFields = parseEditedFields(existingRow['edited_fields']);
      }

      final Map<String, dynamic> payload = buildUpdatePayload(
        patch,
        existingEditedFields: existingEditedFields,
      );

      final Map<String, dynamic>? updatedRow = await client
          .from('saved_items')
          .update(payload)
          .eq('id', id)
          .isFilter('deleted_at', null)
          .select()
          .maybeSingle();

      if (updatedRow == null) {
        throw const LibraryFailureException('Saved item was not found.');
      }
      return mapRow(updatedRow);
    } on PostgrestException catch (error) {
      throw LibraryFailureException(error.message);
    }
  }

  @override
  Future<void> deleteItem(String id) async {
    final SupabaseClient client = _requireClient();

    try {
      await client.from('saved_items').delete().eq('id', id);
    } on PostgrestException catch (error) {
      throw LibraryFailureException(error.message);
    }
  }

  SupabaseClient _requireClient() {
    final SupabaseClient? client = _client;
    if (client == null) {
      throw const LibraryConfigurationException(
        'Cloud library is not configured in this build. Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY to edit or delete saved items.',
      );
    }
    return client;
  }

  /// Maps a `public.saved_items` database row into a [SavedItem] domain entity.
  static SavedItem mapRow(Map<String, dynamic> row) {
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
      hashtags: _parseHashtags(row['hashtags']),
      userNotes: row['user_notes'] as String?,
      editedFields: parseEditedFields(row['edited_fields']),
      isFavorite: (row['is_favorite'] as bool?) ?? false,
      isArchived: (row['is_archived'] as bool?) ?? false,
      isOfflineAvailable: (row['is_offline_available'] as bool?) ?? false,
      savedAt: _parseTimestamp(row['saved_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: _parseTimestamp(row['updated_at']),
    );
  }

  /// Parses `edited_fields` jsonb (object `{"title": true}` or array) into keys.
  static Set<String> parseEditedFields(Object? raw) {
    if (raw is Map) {
      return <String>{
        for (final MapEntry<Object?, Object?> entry in raw.entries)
          if (entry.key != null &&
              entry.value != null &&
              entry.value != false &&
              entry.key.toString().isNotEmpty)
            entry.key.toString(),
      };
    }
    if (raw is Iterable) {
      return <String>{
        for (final Object? entry in raw)
          if (entry != null && entry.toString().isNotEmpty) entry.toString(),
      };
    }
    return const <String>{};
  }

  /// Encodes edited field keys into the canonical `edited_fields` jsonb object.
  static Map<String, bool> encodeEditedFields(Set<String> fields) {
    final List<String> sorted = fields.toList()..sort();
    return <String, bool>{
      for (final String key in sorted) key: true,
    };
  }

  /// Builds the `public.saved_items` update payload from [patch], preserving
  /// [existingEditedFields] and recording newly touched metadata keys.
  static Map<String, dynamic> buildUpdatePayload(
    SavedItemPatch patch, {
    Set<String> existingEditedFields = const <String>{},
  }) {
    final Map<String, dynamic> payload = <String, dynamic>{};

    if (patch.title != null) {
      payload['title'] = patch.title!.trim();
    }
    if (patch.clearDescription) {
      payload['description'] = null;
    } else if (patch.description != null) {
      payload['description'] = patch.description!.trim();
    }
    if (patch.clearCategory) {
      payload['category'] = null;
    } else if (patch.category != null) {
      final String trimmedCategory = patch.category!.trim();
      payload['category'] = trimmedCategory.isEmpty ? null : trimmedCategory;
    }
    if (patch.hashtags != null) {
      payload['hashtags'] = patch.hashtags!
          .map((String tag) => tag.trim().replaceFirst(RegExp(r'^#+'), ''))
          .where((String tag) => tag.isNotEmpty)
          .toList();
    }
    if (patch.clearUserNotes) {
      payload['user_notes'] = null;
    } else if (patch.userNotes != null) {
      payload['user_notes'] = patch.userNotes!.trim();
    }
    if (patch.isFavorite != null) {
      payload['is_favorite'] = patch.isFavorite;
    }
    if (patch.isArchived != null) {
      payload['is_archived'] = patch.isArchived;
    }

    if (patch.editedFieldsOverride != null) {
      payload['edited_fields'] =
          encodeEditedFields(patch.editedFieldsOverride!);
    } else if (patch.touchedMetadataFields.isNotEmpty) {
      final Set<String> merged = <String>{
        ...existingEditedFields,
        ...patch.touchedMetadataFields,
      };
      payload['edited_fields'] = encodeEditedFields(merged);
    }

    return payload;
  }

  static List<String> _parseHashtags(Object? raw) {
    if (raw is! Iterable) {
      return const <String>[];
    }
    return raw
        .whereType<Object>()
        .map((Object tag) => tag.toString().trim())
        .where((String tag) => tag.isNotEmpty)
        .toList();
  }

  static DateTime? _parseTimestamp(Object? raw) {
    if (raw is DateTime) {
      return raw;
    }
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    return null;
  }
}
