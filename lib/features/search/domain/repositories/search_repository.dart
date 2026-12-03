import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';

/// Abstract repository contract for keyword and semantic search across saved items.
abstract interface class SearchRepository {
  /// Executes [query] and returns ranked [SearchResult] matches.
  Future<List<SearchResult>> search(SearchQuery query);
}
