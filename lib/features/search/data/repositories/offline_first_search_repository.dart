import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

/// Offline-first [SearchRepository] falling back to local Drift SQLite keyword
/// search when remote keyword FTS fails due to offline/network errors.
class OfflineFirstSearchRepository implements SearchRepository {
  OfflineFirstSearchRepository({
    required this._remote,
    required this._database,
    required this._userId,
    this._onOfflineFallback,
  });

  final SearchRepository _remote;
  final SaveboxDatabase _database;
  final String _userId;
  final void Function(String error)? _onOfflineFallback;

  @override
  Future<List<SearchResult>> search(SearchQuery query) async {
    try {
      return await _remote.search(query);
    } catch (error) {
      if (query.mode == SearchMode.keyword && _isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        final List<SavedItem> localMatches = await _database.searchLocalItems(
          _userId,
          query.text,
          platform: query.platform,
          category: query.category,
          collectionId: query.collectionId,
          limit: query.limit,
        );
        return localMatches
            .map(
              (SavedItem item) => SearchResult(
                item: item,
                mode: SearchMode.keyword,
                score: 1.0,
                matchedSnippet: SupabaseSearchRepository.buildMatchedSnippet(
                  item,
                  query.text,
                ),
              ),
            )
            .toList();
      }
      rethrow;
    }
  }

  static bool _isRecoverableOfflineError(Object error) {
    if (error is SearchConfigurationException ||
        error is SemanticSearchUnavailableException) {
      return false;
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is AuthRetryableFetchException) {
      return true;
    }
    if (error is SearchFailureException || error is PostgrestException) {
      final String msg = error.toString().toLowerCase();
      return msg.contains('socket') ||
          msg.contains('network') ||
          msg.contains('host lookup') ||
          msg.contains('timed out') ||
          msg.contains('connection') ||
          msg.contains('offline');
    }
    return false;
  }
}
