import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown when loading dashboard data from Supabase fails.
class DashboardFailureException implements Exception {
  const DashboardFailureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Supabase-backed [DashboardRepository] loading live recent items and
/// collections when configured and signed in, otherwise returning an honest
/// empty state.
class SupabaseDashboardRepository implements DashboardRepository {
  const SupabaseDashboardRepository(
    this._client, {
    this.isCloudConfigured = true,
  });

  final SupabaseClient? _client;
  final bool isCloudConfigured;

  static const int _recentItemsLimit = 10;
  static const int _collectionsLimit = 10;

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    final SupabaseClient? client = _client;
    if (client == null || client.auth.currentUser == null) {
      return DashboardOverview.empty(
        syncState: isCloudConfigured
            ? SyncConnectionState.localOnly
            : SyncConnectionState.notConfigured,
        selectedPlatformFilter: platformFilter,
      );
    }

    try {
      PostgrestFilterBuilder<PostgrestList> recentQuery = client
          .from('saved_items')
          .select(
            'id, title, source_url, platform, saved_at, category, ai_category, hashtags, thumbnail_url',
          )
          .isFilter('deleted_at', null)
          .eq('is_archived', false);

      if (platformFilter != null) {
        recentQuery = recentQuery.eq('platform', platformFilter.id);
      }

      final Future<List<Map<String, dynamic>>> recentFuture = recentQuery
          .order('saved_at', ascending: false)
          .limit(_recentItemsLimit);

      final Future<int> totalSavedFuture = client
          .from('saved_items')
          .count(CountOption.exact)
          .isFilter('deleted_at', null)
          .eq('is_archived', false);

      final Future<List<Map<String, dynamic>>> collectionsFuture = client
          .from('collections')
          .select('id, name, description')
          .order('updated_at', ascending: false)
          .limit(_collectionsLimit);

      final Future<int> totalCollectionsFuture =
          client.from('collections').count(CountOption.exact);

      final List<Object> results = await Future.wait<Object>(<Future<Object>>[
        recentFuture,
        totalSavedFuture,
        collectionsFuture,
        totalCollectionsFuture,
      ]);

      final List<Map<String, dynamic>> recentRows =
          results[0] as List<Map<String, dynamic>>;
      final int totalSavedCount = results[1] as int;
      final List<Map<String, dynamic>> collectionRows =
          results[2] as List<Map<String, dynamic>>;
      final int totalCollectionsCount = results[3] as int;

      final List<String> collectionIds = collectionRows
          .map((Map<String, dynamic> row) => row['id'])
          .whereType<String>()
          .toList();

      Map<String, int> itemCountsByCollection = const <String, int>{};
      if (collectionIds.isNotEmpty) {
        final List<Map<String, dynamic>> membershipRows = await client
            .from('collection_items')
            .select('collection_id')
            .inFilter('collection_id', collectionIds);
        itemCountsByCollection = countCollectionItems(membershipRows);
      }

      final List<SavedItemSummary> recentItems =
          recentRows.map(mapSavedItemSummary).toList();
      final List<CollectionSummary> collections = collectionRows
          .map(
            (Map<String, dynamic> row) => mapCollectionSummary(
              row,
              itemCount: itemCountsByCollection[row['id']] ?? 0,
            ),
          )
          .toList();

      return DashboardOverview(
        recentItems: recentItems,
        collections: collections,
        totalSavedCount: totalSavedCount,
        totalCollectionsCount: totalCollectionsCount,
        offlineCachedCount: 0,
        syncState: SyncConnectionState.synced,
        selectedPlatformFilter: platformFilter,
      );
    } on PostgrestException catch (error) {
      throw DashboardFailureException(error.message);
    }
  }

  /// Maps a `public.saved_items` row into a [SavedItemSummary].
  static SavedItemSummary mapSavedItemSummary(Map<String, dynamic> row) {
    final String? userCategory = row['category'] as String?;
    final String? aiCategory = row['ai_category'] as String?;
    final String? resolvedCategory =
        userCategory != null && userCategory.trim().isNotEmpty
            ? userCategory.trim()
            : (aiCategory != null && aiCategory.trim().isNotEmpty
                ? aiCategory.trim()
                : null);

    final Object? rawTags = row['hashtags'];
    final List<String> hashtags = rawTags is Iterable
        ? rawTags
            .whereType<Object>()
            .map((Object tag) => tag.toString().trim())
            .where((String tag) => tag.isNotEmpty)
            .toList()
        : const <String>[];

    final Object? rawSavedAt = row['saved_at'];
    final DateTime savedAt = rawSavedAt is DateTime
        ? rawSavedAt
        : (rawSavedAt is String
                ? DateTime.tryParse(rawSavedAt)
                : null) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return SavedItemSummary(
      id: (row['id'] as String?) ?? '',
      title: (row['title'] as String?) ?? '',
      sourceUrl: (row['source_url'] as String?) ?? '',
      platform: SocialPlatform.fromId(row['platform'] as String?),
      savedAt: savedAt,
      category: resolvedCategory,
      hashtags: hashtags,
      thumbnailUrl: row['thumbnail_url'] as String?,
      isOfflineAvailable: (row['is_offline_available'] as bool?) ?? false,
    );
  }

  /// Maps a `public.collections` row into a [CollectionSummary].
  static CollectionSummary mapCollectionSummary(
    Map<String, dynamic> row, {
    int itemCount = 0,
  }) {
    return CollectionSummary(
      id: (row['id'] as String?) ?? '',
      name: (row['name'] as String?) ?? '',
      itemCount: itemCount,
      description: row['description'] as String?,
    );
  }

  /// Aggregates `collection_items` membership rows into per-collection counts.
  static Map<String, int> countCollectionItems(
    List<Map<String, dynamic>> membershipRows,
  ) {
    final Map<String, int> counts = <String, int>{};
    for (final Map<String, dynamic> row in membershipRows) {
      final Object? id = row['collection_id'];
      if (id is String && id.isNotEmpty) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }
}
