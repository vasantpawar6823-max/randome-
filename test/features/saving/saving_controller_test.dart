import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/dashboard/domain/entities/collection_summary.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/entities/saved_item_summary.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/library_repository.dart';
import 'package:savebox/features/saving/application/saving_controller.dart';
import 'package:savebox/features/saving/application/share_intent_coordinator.dart';
import 'package:savebox/features/saving/data/repositories/fastapi_saving_repository.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/repositories/saving_repository.dart';

class _FakeSavingRepository implements SavingRepository {
  _FakeSavingRepository({this.resultToReturn, this.errorToThrow});

  SaveIngestResult? resultToReturn;
  Object? errorToThrow;
  int callCount = 0;

  @override
  Future<SaveIngestResult> ingestUrl({
    required String sharedText,
    String? collectionId,
    String? userNotes,
  }) async {
    callCount++;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return resultToReturn!;
  }
}

class _CountingLibraryRepository implements LibraryRepository {
  int fetchCalls = 0;

  @override
  Future<List<SavedItem>> fetchItems({
    LibraryQuery query = const LibraryQuery(),
  }) async {
    fetchCalls++;
    return const <SavedItem>[];
  }

  @override
  Future<SavedItem?> fetchItemById(String id) async => null;

  @override
  Future<SavedItem> updateItem(String id, SavedItemPatch patch) =>
      throw UnimplementedError();

  @override
  Future<void> deleteItem(String id) => throw UnimplementedError();
}

class _CountingDashboardRepository implements DashboardRepository {
  int fetchCalls = 0;

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    fetchCalls++;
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

class _FakeShareIntentSource implements ShareIntentSource {
  _FakeShareIntentSource({
    this.initialMedia = const <SharedMediaFile>[],
    this.throwMissingPluginOnInit = false,
  });

  final List<SharedMediaFile> initialMedia;
  final bool throwMissingPluginOnInit;
  final StreamController<List<SharedMediaFile>> controller =
      StreamController<List<SharedMediaFile>>.broadcast();
  int resetCount = 0;

  @override
  Future<List<SharedMediaFile>> getInitialMedia() async {
    if (throwMissingPluginOnInit) {
      throw MissingPluginException('No implementation on desktop test host');
    }
    return initialMedia;
  }

  @override
  Stream<List<SharedMediaFile>> getMediaStream() => controller.stream;

  @override
  Future<void> reset() async {
    resetCount++;
  }

  Future<void> dispose() => controller.close();
}

void main() {
  group('SavingController', () {
    test('ingests URL and invalidates libraryControllerProvider and dashboardControllerProvider', () async {
      final _CountingLibraryRepository libraryRepo = _CountingLibraryRepository();
      final _CountingDashboardRepository dashboardRepo =
          _CountingDashboardRepository();
      final SaveIngestResult expected = SaveIngestResult(
        item: SavedItem(
          id: 'saved-1',
          userId: 'user-1',
          sourceUrl: 'https://dart.dev',
          platform: SocialPlatform.website,
          title: 'Dart',
          savedAt: DateTime.utc(2026, 12, 3),
        ),
        isDuplicate: false,
        extractionStatus: 'complete',
      );
      final _FakeSavingRepository savingRepo =
          _FakeSavingRepository(resultToReturn: expected);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(libraryRepo),
          dashboardRepositoryProvider.overrideWithValue(dashboardRepo),
          savingRepositoryProvider.overrideWithValue(savingRepo),
        ],
      );
      addTearDown(container.dispose);

      // Prime both providers so invalidation forces a reload.
      await container.read(libraryControllerProvider.future);
      await container.read(dashboardControllerProvider.future);
      expect(libraryRepo.fetchCalls, 1);
      expect(dashboardRepo.fetchCalls, 1);

      final SaveIngestResult? result = await container
          .read(savingControllerProvider.notifier)
          .ingestUrl(sharedText: 'https://dart.dev');

      expect(result, expected);
      expect(container.read(savingControllerProvider).lastResult, expected);
      expect(container.read(savingControllerProvider).errorMessage, isNull);

      await container.read(libraryControllerProvider.future);
      await container.read(dashboardControllerProvider.future);
      expect(libraryRepo.fetchCalls, 2);
      expect(dashboardRepo.fetchCalls, 2);
    });

    test('surfaces SavingConfigurationException without invalidating caches', () async {
      final _CountingLibraryRepository libraryRepo = _CountingLibraryRepository();
      final _CountingDashboardRepository dashboardRepo =
          _CountingDashboardRepository();
      final _FakeSavingRepository savingRepo = _FakeSavingRepository(
        errorToThrow: const SavingConfigurationException(
          'Backend API URL is not configured.',
        ),
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(libraryRepo),
          dashboardRepositoryProvider.overrideWithValue(dashboardRepo),
          savingRepositoryProvider.overrideWithValue(savingRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(libraryControllerProvider.future);
      await container.read(dashboardControllerProvider.future);

      final SaveIngestResult? result = await container
          .read(savingControllerProvider.notifier)
          .ingestUrl(sharedText: 'https://dart.dev');

      expect(result, isNull);
      expect(
        container.read(savingControllerProvider).errorMessage,
        'Backend API URL is not configured.',
      );
      expect(libraryRepo.fetchCalls, 1);
      expect(dashboardRepo.fetchCalls, 1);
    });
  });

  group('ShareIntentCoordinator', () {
    test('captures initial share media and resets source', () async {
      final _FakeShareIntentSource source = _FakeShareIntentSource(
        initialMedia: <SharedMediaFile>[
          SharedMediaFile(
            path: 'https://youtu.be/dQw4w9WgXcQ?si=share1',
            type: SharedMediaType.url,
            message: 'Great talk',
          ),
        ],
      );
      addTearDown(source.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          shareIntentSourceProvider.overrideWithValue(source),
        ],
      );
      addTearDown(container.dispose);

      container.read(shareIntentCoordinatorProvider);
      await Future<void>.delayed(Duration.zero);

      final ShareIntentState state =
          container.read(shareIntentCoordinatorProvider);
      expect(
        state.pendingSharedText,
        'Great talk\nhttps://youtu.be/dQw4w9WgXcQ?si=share1',
      );
      expect(source.resetCount, 1);
    });

    test('captures stream share intents while app is running', () async {
      final _FakeShareIntentSource source = _FakeShareIntentSource();
      addTearDown(source.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          shareIntentSourceProvider.overrideWithValue(source),
        ],
      );
      addTearDown(container.dispose);

      container.read(shareIntentCoordinatorProvider);
      source.controller.add(<SharedMediaFile>[
        SharedMediaFile(
          path: 'https://www.instagram.com/reel/abc123/',
          type: SharedMediaType.text,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(shareIntentCoordinatorProvider).pendingSharedText,
        'https://www.instagram.com/reel/abc123/',
      );
    });

    test('handles MissingPluginException gracefully without throwing', () async {
      final _FakeShareIntentSource source = _FakeShareIntentSource(
        throwMissingPluginOnInit: true,
      );
      addTearDown(source.dispose);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          shareIntentSourceProvider.overrideWithValue(source),
        ],
      );
      addTearDown(container.dispose);

      final ShareIntentState initial =
          container.read(shareIntentCoordinatorProvider);
      await Future<void>.delayed(Duration.zero);

      expect(initial.pendingSharedText, isNull);
      expect(
        container.read(shareIntentCoordinatorProvider).pendingSharedText,
        isNull,
      );
    });
  });
}
