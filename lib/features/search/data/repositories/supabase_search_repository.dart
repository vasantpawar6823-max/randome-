import 'package:flutter/foundation.dart';
import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown when keyword search is requested without Supabase configuration.
class SearchConfigurationException implements Exception {
  const SearchConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when semantic search is requested before Phase 4 backend/pgvector setup.
class SemanticSearchUnavailableException implements Exception {
  const SemanticSearchUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when a search query fails at runtime.
class SearchFailureException implements Exception {
  const SearchFailureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Supabase-backed [SearchRepository] supporting PostgreSQL FTS keyword search
/// and honest Phase 4 semantic-search dependency reporting.
class SupabaseSearchRepository implements SearchRepository {
  const SupabaseSearchRepository(
    this._client, {
    this.apiBaseUrl = AppConfig.apiBaseUrl,
    this.semanticRpcName,
  });

  final SupabaseClient? _client;
  final String apiBaseUrl;
  final String? semanticRpcName;

  /// Default explanation surfaced when semantic search dependencies are absent.
  static const String defaultSemanticUnavailableMessage =
      'AI semantic search requires the Phase 4 FastAPI embedding pipeline (SAVEBOX_API_BASE_URL) and Supabase pgvector similarity RPC to embed queries and rank saved items. Use Keyword mode for PostgreSQL full-text search.';

  /// Whether Supabase cloud search is configured.
  bool get isCloudConfigured => _client != null;

  /// Whether both cloud storage and Phase 4 semantic RPC/backend are configured.
  bool get isSemanticConfigured =>
      _client != null &&
      apiBaseUrl.trim().isNotEmpty &&
      semanticRpcName != null &&
      semanticRpcName!.trim().isNotEmpty;

  @override
  Future<List<SearchResult>> search(SearchQuery query) async {
    if (query.mode == SearchMode.semantic) {
      return _searchSemantic(query);
    }
    return _searchKeyword(query);
  }

  Future<List<SearchResult>> _searchKeyword(SearchQuery query) async {
    final SupabaseClient? client = _client;
    if (client == null) {
      throw const SearchConfigurationException(
        'Cloud search is not configured. Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY to enable PostgreSQL full-text search.',
      );
    }
    if (client.auth.currentUser == null) {
      throw const SearchFailureException(
        'Sign in with your SAVEBOX account to search your saved items.',
      );
    }
    if (query.isEmpty) {
      return const <SearchResult>[];
    }

    try {
      List<String>? collectionItemIds;
      final String? collectionId = query.collectionId?.trim();
      if (collectionId != null && collectionId.isNotEmpty) {
        final List<Map<String, dynamic>> membershipRows = await client
            .from('collection_items')
            .select('item_id')
            .eq('collection_id', collectionId);
        collectionItemIds = membershipRows
            .map((Map<String, dynamic> row) => row['item_id'])
            .whereType<String>()
            .toList();
        if (collectionItemIds.isEmpty) {
          return const <SearchResult>[];
        }
      }

      PostgrestFilterBuilder<List<Map<String, dynamic>>> builder = client
          .from('saved_items')
          .select()
          .isFilter('deleted_at', null);

      if (collectionItemIds != null) {
        builder = builder.inFilter('id', collectionItemIds);
      }
      if (query.platform != null) {
        builder = builder.eq('platform', query.platform!.id);
      }
      final String? category = query.category?.trim();
      if (category != null && category.isNotEmpty) {
        builder = builder.eq('category', category);
      }
      final String trimmedText = query.text.trim();
      if (trimmedText.isNotEmpty) {
        builder = builder.textSearch(
          'search_vector',
          trimmedText,
          config: 'english',
          type: TextSearchType.websearch,
        );
      }

      final int safeLimit = query.limit < 1 ? 25 : query.limit;
      final int safeOffset = query.offset < 0 ? 0 : query.offset;
      final List<Map<String, dynamic>> rows = await builder
          .order('saved_at', ascending: false)
          .range(safeOffset, safeOffset + safeLimit - 1);

      return List<SearchResult>.generate(rows.length, (int index) {
        final SavedItem item = mapSavedItemRow(rows[index]);
        return SearchResult(
          item: item,
          mode: SearchMode.keyword,
          score: 1.0 - (index * 0.01).clamp(0.0, 0.99),
          matchedSnippet: buildMatchedSnippet(item, trimmedText),
        );
      });
    } on PostgrestException catch (error) {
      throw SearchFailureException(error.message);
    }
  }

  Future<List<SearchResult>> _searchSemantic(SearchQuery query) async {
    if (!isSemanticConfigured) {
      throw const SemanticSearchUnavailableException(
        defaultSemanticUnavailableMessage,
      );
    }

    final SupabaseClient client = _client!;
    if (client.auth.currentUser == null) {
      throw const SearchFailureException(
        'Sign in with your SAVEBOX account to search your saved items.',
      );
    }
    if (query.isEmpty) {
      return const <SearchResult>[];
    }

    try {
      final Object? response = await client.rpc<Object?>(
        semanticRpcName!,
        params: <String, dynamic>{
          'query_text': query.text.trim(),
          'filter_platform': query.platform?.id,
          'filter_category': query.category,
          'filter_collection_id': query.collectionId,
          'match_count': query.limit,
          'match_offset': query.offset,
        },
      );

      if (response is! List<Object?>) {
        return const <SearchResult>[];
      }

      final List<SearchResult> results = <SearchResult>[];
      for (final Object? entry in response) {
        if (entry is Map) {
          final Map<String, dynamic> row = Map<String, dynamic>.from(entry);
          final SavedItem item = mapSavedItemRow(row);
          final double score = (row['similarity'] as num?)?.toDouble() ??
              (row['score'] as num?)?.toDouble() ??
              0.0;
          results.add(
            SearchResult(
              item: item,
              mode: SearchMode.semantic,
              score: score,
              matchedSnippet: buildMatchedSnippet(item, query.text.trim()),
            ),
          );
        }
      }
      return results;
    } on PostgrestException catch (error) {
      if (error.code == '42883' || error.code == 'PGRST202') {
        throw const SemanticSearchUnavailableException(
          defaultSemanticUnavailableMessage,
        );
      }
      throw SearchFailureException(error.message);
    }
  }

  /// Extracts a concise matching snippet from an item's text fields for [queryText].
  @visibleForTesting
  static String? buildMatchedSnippet(SavedItem item, String queryText) {
    final List<String> candidates = <String>[
      if (item.aiSummary != null && item.aiSummary!.trim().isNotEmpty)
        item.aiSummary!.trim(),
      if (item.description != null && item.description!.trim().isNotEmpty)
        item.description!.trim(),
      if (item.userNotes != null && item.userNotes!.trim().isNotEmpty)
        item.userNotes!.trim(),
    ];

    if (candidates.isEmpty) {
      return null;
    }

    final List<String> tokens = queryText
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((String token) => token.length >= 2)
        .toList();

    for (final String candidate in candidates) {
      final String lower = candidate.toLowerCase();
      if (tokens.any(lower.contains)) {
        return candidate;
      }
    }
    return candidates.first;
  }

  /// Maps a Supabase `saved_items` row into a [SavedItem] entity.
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
