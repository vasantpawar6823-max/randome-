import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/dashboard/data/repositories/supabase_dashboard_repository.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

/// Offline-first [DashboardRepository] falling back to Drift SQLite cache
/// whenever the device is offline or remote requests fail transiently.
class OfflineFirstDashboardRepository implements DashboardRepository {
  OfflineFirstDashboardRepository({
    required this._remote,
    required this._database,
    required this._userId,
    this._onOfflineFallback,
  });

  final DashboardRepository _remote;
  final SaveboxDatabase _database;
  final String _userId;
  final void Function(String error)? _onOfflineFallback;

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    try {
      final DashboardOverview remoteOverview =
          await _remote.fetchOverview(platformFilter: platformFilter);
      final int cachedCount = await _database.countCachedItems(_userId);
      final int pendingOutbox = await _database.countPendingOutbox(_userId);
      return DashboardOverview(
        recentItems: remoteOverview.recentItems,
        collections: remoteOverview.collections,
        totalSavedCount: remoteOverview.totalSavedCount,
        totalCollectionsCount: remoteOverview.totalCollectionsCount,
        offlineCachedCount: cachedCount,
        syncState: pendingOutbox > 0
            ? SyncConnectionState.offline
            : remoteOverview.syncState,
        selectedPlatformFilter: remoteOverview.selectedPlatformFilter,
      );
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        return _buildFromLocalCache(platformFilter: platformFilter);
      }
      rethrow;
    }
  }

  Future<DashboardOverview> _buildFromLocalCache({
    SocialPlatform? platformFilter,
  }) async {
    final List<SavedItem> recent = await _database.fetchLocalItems(
      _userId,
      query: LibraryQuery(
        platform: platformFilter,
        includeArchived: false,
        limit: 10,
      ),
    );
    final int totalSavedCount = await _database.countCachedItems(_userId);
    final List<UserCollection> cols =
        await _database.fetchLocalCollections(_userId);

    return DashboardOverview(
      recentItems: recent
          .map(
            (SavedItem item) => SavedItemSummary(
              id: item.id,
              title: item.title,
              sourceUrl: item.sourceUrl,
              platform: item.platform,
              savedAt: item.savedAt,
              category: item.category ?? item.aiCategory,
              hashtags: item.hashtags,
              thumbnailUrl: item.thumbnailUrl,
              isOfflineAvailable: true,
            ),
          )
          .toList(),
      collections: cols
          .take(10)
          .map(
            (UserCollection col) => CollectionSummary(
              id: col.id,
              name: col.name,
              itemCount: col.itemCount,
              description: col.description,
            ),
          )
          .toList(),
      totalSavedCount: totalSavedCount,
      totalCollectionsCount: cols.length,
      offlineCachedCount: totalSavedCount,
      syncState: SyncConnectionState.offline,
      selectedPlatformFilter: platformFilter,
    );
  }

  static bool _isRecoverableOfflineError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is AuthRetryableFetchException) {
      return true;
    }
    if (error is DashboardFailureException || error is PostgrestException) {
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
