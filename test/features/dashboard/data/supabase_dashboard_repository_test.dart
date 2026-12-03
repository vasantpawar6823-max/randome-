import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/dashboard/data/repositories/empty_dashboard_repository.dart';
import 'package:savebox/features/dashboard/data/repositories/supabase_dashboard_repository.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';

void main() {
  group('SupabaseDashboardRepository fallback and mapping', () {
    test('falls back cleanly to empty state when unconfigured or signed out', () async {
      const SupabaseDashboardRepository unconfigured =
          SupabaseDashboardRepository(null, isCloudConfigured: false);
      final DashboardOverview unconfiguredOverview =
          await unconfigured.fetchOverview(
        platformFilter: SocialPlatform.youtube,
      );
      expect(unconfiguredOverview.isEmpty, isTrue);
      expect(unconfiguredOverview.syncState, SyncConnectionState.notConfigured);
      expect(
        unconfiguredOverview.selectedPlatformFilter,
        SocialPlatform.youtube,
      );

      const SupabaseDashboardRepository signedOut =
          SupabaseDashboardRepository(null, isCloudConfigured: true);
      final DashboardOverview signedOutOverview =
          await signedOut.fetchOverview();
      expect(signedOutOverview.isEmpty, isTrue);
      expect(signedOutOverview.syncState, SyncConnectionState.localOnly);
    });

    test('dashboardRepositoryProvider falls back to EmptyDashboardRepository when unconfigured', () {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final DashboardRepository repo =
          container.read(dashboardRepositoryProvider);
      expect(repo, isA<EmptyDashboardRepository>());
    });

    test('mapSavedItemSummary and mapCollectionSummary map Supabase rows accurately', () {
      final SavedItemSummary item =
          SupabaseDashboardRepository.mapSavedItemSummary(<String, dynamic>{
        'id': 'item-1',
        'title': 'Vector Search Architecture',
        'source_url': 'https://youtube.com/watch?v=123',
        'platform': 'youtube',
        'saved_at': '2026-11-25T09:00:00.000Z',
        'category': null,
        'ai_category': 'AI & Search',
        'hashtags': <String>['pgvector', 'embeddings'],
        'thumbnail_url': 'https://img.youtube.com/vi/123/0.jpg',
      });

      expect(item.id, 'item-1');
      expect(item.platform, SocialPlatform.youtube);
      expect(item.category, 'AI & Search');
      expect(item.hashtags, <String>['pgvector', 'embeddings']);
      expect(item.savedAt, DateTime.utc(2026, 11, 25, 9));

      final Map<String, int> counts =
          SupabaseDashboardRepository.countCollectionItems(<Map<String, dynamic>>[
        <String, dynamic>{'collection_id': 'col-1'},
        <String, dynamic>{'collection_id': 'col-1'},
        <String, dynamic>{'collection_id': 'col-2'},
      ]);
      expect(counts, <String, int>{'col-1': 2, 'col-2': 1});

      final CollectionSummary collection =
          SupabaseDashboardRepository.mapCollectionSummary(
        <String, dynamic>{
          'id': 'col-1',
          'name': 'Engineering',
          'description': 'Architecture articles',
        },
        itemCount: counts['col-1'] ?? 0,
      );
      expect(collection.id, 'col-1');
      expect(collection.name, 'Engineering');
      expect(collection.itemCount, 2);
      expect(collection.description, 'Architecture articles');
    });
  });
}
