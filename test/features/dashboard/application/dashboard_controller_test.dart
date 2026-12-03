import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';

class _StubDashboardRepository implements DashboardRepository {
  _StubDashboardRepository({this.shouldThrow = false});

  final bool shouldThrow;

  final List<SavedItemSummary> _items = <SavedItemSummary>[
    SavedItemSummary(
      id: '1',
      title: 'Flutter Architecture Guide',
      sourceUrl: 'https://youtube.com/watch?v=test1',
      platform: SocialPlatform.youtube,
      savedAt: DateTime(2026, 11, 1),
      category: 'Engineering',
      hashtags: const <String>['flutter', 'architecture'],
    ),
    SavedItemSummary(
      id: '2',
      title: 'Minimalist UI Inspiration',
      sourceUrl: 'https://instagram.com/p/test2',
      platform: SocialPlatform.instagram,
      savedAt: DateTime(2026, 11, 2),
      category: 'Design',
      isOfflineAvailable: true,
    ),
  ];

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    if (shouldThrow) {
      throw StateError('Simulated repository failure');
    }

    final List<SavedItemSummary> filtered = platformFilter == null
        ? _items
        : _items
            .where((SavedItemSummary item) => item.platform == platformFilter)
            .toList();

    return DashboardOverview(
      recentItems: filtered,
      collections: const <CollectionSummary>[
        CollectionSummary(id: 'c1', name: 'Engineering', itemCount: 1),
      ],
      totalSavedCount: _items.length,
      totalCollectionsCount: 1,
      offlineCachedCount: 1,
      syncState: SyncConnectionState.synced,
      selectedPlatformFilter: platformFilter,
    );
  }
}

void main() {
  group('DashboardController', () {
    test('loads overview and filters by selected platform', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(
            _StubDashboardRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final DashboardOverview initial =
          await container.read(dashboardControllerProvider.future);
      expect(initial.recentItems.length, 2);
      expect(initial.selectedPlatformFilter, isNull);

      await container
          .read(dashboardControllerProvider.notifier)
          .selectPlatform(SocialPlatform.youtube);

      final DashboardOverview filtered =
          container.read(dashboardControllerProvider).requireValue;
      expect(filtered.selectedPlatformFilter, SocialPlatform.youtube);
      expect(filtered.recentItems.length, 1);
      expect(filtered.recentItems.first.platform, SocialPlatform.youtube);

      await container
          .read(dashboardControllerProvider.notifier)
          .selectPlatform(null);
      final DashboardOverview cleared =
          container.read(dashboardControllerProvider).requireValue;
      expect(cleared.recentItems.length, 2);
    });

    test('surfaces repository error via AsyncError during refresh', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(
            _StubDashboardRepository(shouldThrow: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardControllerProvider.future),
        throwsStateError,
      );

      await container.read(dashboardControllerProvider.notifier).refresh();
      expect(container.read(dashboardControllerProvider).hasError, isTrue);
    });
  });
}
