import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';

/// Aggregate state displayed by the SAVEBOX Home Dashboard.
@immutable
class DashboardOverview {
  const DashboardOverview({
    required this.recentItems,
    required this.collections,
    required this.totalSavedCount,
    required this.totalCollectionsCount,
    required this.offlineCachedCount,
    required this.syncState,
    this.selectedPlatformFilter,
  });

  /// Constructs an empty initial overview before persistence is connected.
  const DashboardOverview.empty({
    this.syncState = SyncConnectionState.notConfigured,
    this.selectedPlatformFilter,
  })  : recentItems = const <SavedItemSummary>[],
        collections = const <CollectionSummary>[],
        totalSavedCount = 0,
        totalCollectionsCount = 0,
        offlineCachedCount = 0;

  final List<SavedItemSummary> recentItems;
  final List<CollectionSummary> collections;
  final int totalSavedCount;
  final int totalCollectionsCount;
  final int offlineCachedCount;
  final SyncConnectionState syncState;
  final SocialPlatform? selectedPlatformFilter;

  bool get isEmpty => recentItems.isEmpty && collections.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DashboardOverview &&
          runtimeType == other.runtimeType &&
          listEquals(recentItems, other.recentItems) &&
          listEquals(collections, other.collections) &&
          totalSavedCount == other.totalSavedCount &&
          totalCollectionsCount == other.totalCollectionsCount &&
          offlineCachedCount == other.offlineCachedCount &&
          syncState == other.syncState &&
          selectedPlatformFilter == other.selectedPlatformFilter;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(recentItems),
        Object.hashAll(collections),
        totalSavedCount,
        totalCollectionsCount,
        offlineCachedCount,
        syncState,
        selectedPlatformFilter,
      );
}
