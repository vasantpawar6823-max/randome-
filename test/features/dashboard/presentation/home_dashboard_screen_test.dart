import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/app.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:savebox/features/dashboard/presentation/widgets/platform_filter_strip.dart';

class _PopulatedTestDashboardRepository implements DashboardRepository {
  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    final List<SavedItemSummary> all = <SavedItemSummary>[
      SavedItemSummary(
        id: 'item-1',
        title: 'Supabase Vector Indexing Deep Dive',
        sourceUrl: 'https://youtube.com/watch?v=abc123',
        platform: SocialPlatform.youtube,
        savedAt: DateTime(2026, 11, 10),
        category: 'Databases',
        hashtags: const <String>['pgvector', 'supabase'],
        isOfflineAvailable: true,
      ),
    ];

    final List<SavedItemSummary> filtered = platformFilter == null
        ? all
        : all
            .where((SavedItemSummary item) => item.platform == platformFilter)
            .toList();

    return DashboardOverview(
      recentItems: filtered,
      collections: const <CollectionSummary>[
        CollectionSummary(id: 'col-1', name: 'Backend & AI', itemCount: 1),
      ],
      totalSavedCount: 1,
      totalCollectionsCount: 1,
      offlineCachedCount: 1,
      syncState: SyncConnectionState.synced,
      selectedPlatformFilter: platformFilter,
    );
  }
}

void main() {
  testWidgets('renders honest empty state when no saves exist', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SAVEBOX'), findsOneWidget);
    expect(find.text('Setup Pending'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('No collections yet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No collections yet'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('No saved content yet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No saved content yet'), findsOneWidget);
  });

  testWidgets('renders collections, items, and filters by platform chip', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(
            _PopulatedTestDashboardRepository(),
          ),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Synced'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Backend & AI'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Backend & AI'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Supabase Vector Indexing Deep Dive'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Supabase Vector Indexing Deep Dive'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byType(PlatformFilterStrip),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byType(PlatformFilterStrip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instagram'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('No Instagram saves yet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No Instagram saves yet'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byType(PlatformFilterStrip),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byType(PlatformFilterStrip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Supabase Vector Indexing Deep Dive'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Supabase Vector Indexing Deep Dive'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byType(PlatformFilterStrip),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byType(PlatformFilterStrip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instagram'));
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);

    await tester.ensureVisible(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Supabase Vector Indexing Deep Dive'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Supabase Vector Indexing Deep Dive'), findsOneWidget);
  });

  testWidgets('opens Share Setup bottom sheet from QuickSaveBanner', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Share Setup'));
    await tester.pumpAndSettle();

    expect(find.text('Share Extensions Roadmap'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Share Extensions Roadmap'), findsNothing);
  });

  testWidgets('renders error state and recovers when Retry is tapped', (
    WidgetTester tester,
  ) async {
    final _FlakyTestDashboardRepository repo = _FlakyTestDashboardRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(repo),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load dashboard'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    repo.shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('Could not load dashboard'), findsNothing);
  });

  testWidgets(
      'handles narrow phone viewport and 1.4x text scale without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(
            _LongTextTestDashboardRepository(),
          ),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Backend & Distributed Systems'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Long Category Item'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  });
}

class _FlakyTestDashboardRepository implements DashboardRepository {
  bool shouldFail = true;

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    if (shouldFail) {
      throw StateError('Network timeout');
    }
    return const DashboardOverview(
      recentItems: <SavedItemSummary>[],
      collections: <CollectionSummary>[],
      totalSavedCount: 0,
      totalCollectionsCount: 0,
      offlineCachedCount: 0,
      syncState: SyncConnectionState.synced,
    );
  }
}

class _LongTextTestDashboardRepository implements DashboardRepository {
  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    return DashboardOverview(
      recentItems: <SavedItemSummary>[
        SavedItemSummary(
          id: 'item-long',
          title: 'Long Category Item',
          sourceUrl: 'https://x.com/example/status/123456789',
          platform: SocialPlatform.x,
          savedAt: DateTime(2026, 11, 12),
          category: 'Software Architecture & Distributed Systems',
          hashtags: const <String>['architecture', 'distributed'],
          isOfflineAvailable: true,
        ),
      ],
      collections: const <CollectionSummary>[
        CollectionSummary(
          id: 'col-long',
          name: 'Backend & Distributed Systems',
          itemCount: 42,
        ),
      ],
      totalSavedCount: 1,
      totalCollectionsCount: 1,
      offlineCachedCount: 1,
      syncState: SyncConnectionState.notConfigured,
      selectedPlatformFilter: platformFilter,
    );
  }
}
