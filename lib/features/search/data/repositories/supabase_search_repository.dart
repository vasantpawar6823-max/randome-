import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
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

/// Thrown when semantic search is unavailable due to missing backend/AI config.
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

/// Signature for reading the current user's Bearer access token.
typedef SearchAccessTokenProvider = String? Function();

/// Supabase + FastAPI-backed [SearchRepository] supporting PostgreSQL FTS
/// keyword search and Phase 4 pgvector AI semantic search.
class SupabaseSearchRepository implements SearchRepository {
  SupabaseSearchRepository(
    this._client, {
    this.apiBaseUrl = AppConfig.apiBaseUrl,
    this.semanticRpcName = 'match_saved_items',
    http.Client? httpClient,
    this.accessTokenProvider,
    this.requestTimeout = const Duration(seconds: 20),
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final SupabaseClient? _client;
  final String apiBaseUrl;
  final String? semanticRpcName;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final SearchAccessTokenProvider? accessTokenProvider;
  final Duration requestTimeout;

  /// Default explanation surfaced when semantic search dependencies are absent.
  static const String defaultSemanticUnavailableMessage =
      'AI semantic search requires the Phase 4 FastAPI embedding pipeline (SAVEBOX_API_BASE_URL) and Supabase pgvector similarity RPC to embed queries and rank saved items. Use Keyword mode for PostgreSQL full-text search.';

  /// Whether Supabase cloud search is configured.
  bool get isCloudConfigured => _client != null;

  /// Whether both cloud/auth and Phase 4 FastAPI backend URL are configured.
  bool get isSemanticConfigured =>
      (_client != null || accessTokenProvider != null) &&
      _normalizeBaseUrl(apiBaseUrl).isNotEmpty &&
      semanticRpcName != null &&
      semanticRpcName!.trim().isNotEmpty;

  /// Releases the internally constructed HTTP client, if any.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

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

    final String? accessToken = (accessTokenProvider ??
        () => _client?.auth.currentSession?.accessToken)();
    if (accessToken == null || accessToken.trim().isEmpty) {
      throw const SearchFailureException(
        'Sign in with your SAVEBOX account to search your saved items.',
      );
    }
    if (query.isEmpty) {
      return const <SearchResult>[];
    }

    final String baseUrl = _normalizeBaseUrl(apiBaseUrl);
    final Uri endpoint = Uri.parse('$baseUrl/api/v1/search');
    final Map<String, dynamic> payload = <String, dynamic>{
      'query': query.text.trim(),
      'mode': 'semantic',
      if (query.platform != null) 'platform': query.platform!.id,
      if (query.category != null && query.category!.trim().isNotEmpty)
        'category': query.category!.trim(),
      if (query.collectionId != null && query.collectionId!.trim().isNotEmpty)
        'collection_id': query.collectionId!.trim(),
      'limit': query.limit < 1 ? 20 : query.limit,
    };

    final http.Response response;
    try {
      response = await _httpClient
          .post(
            endpoint,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${accessToken.trim()}',
            },
            body: jsonEncode(payload),
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const SearchFailureException(
        'Semantic search timed out while contacting the SAVEBOX backend.',
      );
    } on http.ClientException catch (error) {
      throw SearchFailureException(
        'Could not reach SAVEBOX search backend: ${error.message}',
      );
    } catch (error) {
      throw SearchFailureException('Semantic search failed: $error');
    }

    if (response.statusCode == 503) {
      throw SemanticSearchUnavailableException(_extractErrorDetail(response));
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SearchFailureException(_extractErrorDetail(response));
    }

    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object from search API.');
      }
      final Object? rawResults = decoded['results'];
      if (rawResults is! List<Object?>) {
        return const <SearchResult>[];
      }

      final List<SearchResult> results = <SearchResult>[];
      for (final Object? entry in rawResults) {
        if (entry is Map) {
          final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
          final Object? rawItem = map['item'];
          if (rawItem is Map) {
            final SavedItem item = mapSavedItemRow(
              Map<String, dynamic>.from(rawItem),
            );
            final double score = (map['score'] as num?)?.toDouble() ?? 0.0;
            final String? snippet = (map['matched_snippet'] as String?) ??
                buildMatchedSnippet(item, query.text.trim());
            results.add(
              SearchResult(
                item: item,
                mode: SearchMode.semantic,
                score: score,
                matchedSnippet: snippet,
              ),
            );
          }
        }
      }
      return results;
    } on FormatException catch (error) {
      throw SearchFailureException(
        'Invalid response from search backend: ${error.message}',
      );
    }
  }

  static String _normalizeBaseUrl(String raw) {
    String trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static String _extractErrorDetail(http.Response response) {
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
        final String detail = (decoded['detail'] as String).trim();
        if (detail.isNotEmpty) {
          return detail;
        }
      }
    } on FormatException {
      // Fall through to status code message.
    }
    return 'Search backend returned HTTP ${response.statusCode}.';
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
