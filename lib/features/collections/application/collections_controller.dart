import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/storage/database_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/collections/data/repositories/offline_first_collections_repository.dart';
import 'package:savebox/features/collections/data/repositories/supabase_collections_repository.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Signature for loading [SavedItem] records assigned to a collection.
typedef CollectionItemsFetcher = Future<List<SavedItem>> Function(
  String collectionId,
);

/// Provides the active [CollectionsRepository] backed by Supabase and Drift cache.
final collectionsRepositoryProvider = Provider<CollectionsRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final SupabaseCollectionsRepository remote =
      SupabaseCollectionsRepository(client);
  final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
  final String? userId = ref.watch(authSessionStateProvider).user?.id;
  if (db == null || userId == null) {
    return remote;
  }
  return OfflineFirstCollectionsRepository(
    remote: remote,
    database: db,
    userId: userId,
    onOfflineFallback: (String error) {
      unawaited(
        ref.read(syncControllerProvider.notifier).markOfflinePending(
              userId,
              error,
            ),
      );
    },
  );
});

/// Provides the loader for items inside a collection detail view.
///
/// Overridable in tests independently of [collectionsRepositoryProvider].
final collectionItemsFetcherProvider = Provider<CollectionItemsFetcher>((
  Ref ref,
) {
  final CollectionsRepository repository =
      ref.watch(collectionsRepositoryProvider);
  if (repository is SupabaseCollectionsRepository) {
    return repository.fetchCollectionItems;
  }
  if (repository is OfflineFirstCollectionsRepository) {
    final SupabaseClient? client = ref.watch(supabaseClientProvider);
    final SupabaseCollectionsRepository remote =
        SupabaseCollectionsRepository(client);
    return (String collectionId) async {
      try {
        return await remote.fetchCollectionItems(collectionId);
      } catch (_) {
        return repository.fetchLocalItemsForCollection(collectionId);
      }
    };
  }
  return (_) async => const <SavedItem>[];
});

/// Loads items belonging to a specific [collectionId].
final collectionItemsProvider = FutureProvider.autoDispose
    .family<List<SavedItem>, String>((Ref ref, String collectionId) async {
  final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
  if (!isCloudConfigured) {
    return const <SavedItem>[];
  }
  final CollectionItemsFetcher fetcher =
      ref.watch(collectionItemsFetcherProvider);
  return fetcher(collectionId);
});

/// Manages the user's collections list and CRUD mutations.
class CollectionsController extends AsyncNotifier<List<UserCollection>> {
  @override
  Future<List<UserCollection>> build() async {
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState session = ref.watch(authSessionStateProvider);
    final CollectionsRepository repository =
        ref.watch(collectionsRepositoryProvider);

    if (!isCloudConfigured) {
      return const <UserCollection>[];
    }
    if (session.isConfigured &&
        !session.isAuthenticated &&
        (repository is SupabaseCollectionsRepository ||
            repository is OfflineFirstCollectionsRepository)) {
      return const <UserCollection>[];
    }
    return repository.fetchCollections();
  }

  /// Reloads all collections from the repository.
  Future<void> refresh() async {
    state = const AsyncLoading<List<UserCollection>>();
    final AsyncValue<List<UserCollection>> next = await AsyncValue.guard(
      () => ref.read(collectionsRepositoryProvider).fetchCollections(),
    );
    if (!ref.mounted) return;
    state = next;
  }

  /// Creates a new collection and updates the loaded collection list.
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final UserCollection created = await ref
        .read(collectionsRepositoryProvider)
        .createCollection(
          name: name,
          description: description,
          iconName: iconName,
          colorHex: colorHex,
        );
    if (!ref.mounted) return created;

    final List<UserCollection> current =
        state.asData?.value ?? const <UserCollection>[];
    final List<UserCollection> updated = <UserCollection>[...current, created]
      ..sort(
        (UserCollection a, UserCollection b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    state = AsyncData<List<UserCollection>>(updated);
    return created;
  }

  /// Updates an existing collection's metadata and refreshes the loaded list.
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    final UserCollection updatedCollection = await ref
        .read(collectionsRepositoryProvider)
        .updateCollection(
          id: id,
          name: name,
          description: description,
          iconName: iconName,
          colorHex: colorHex,
        );
    if (!ref.mounted) return updatedCollection;

    final List<UserCollection> current =
        state.asData?.value ?? const <UserCollection>[];
    final List<UserCollection> updated = current
        .map(
          (UserCollection item) =>
              item.id == id ? updatedCollection : item,
        )
        .toList()
      ..sort(
        (UserCollection a, UserCollection b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    state = AsyncData<List<UserCollection>>(updated);
    return updatedCollection;
  }

  /// Deletes the collection identified by [id].
  Future<void> deleteCollection(String id) async {
    await ref.read(collectionsRepositoryProvider).deleteCollection(id);
    if (!ref.mounted) return;

    final List<UserCollection> current =
        state.asData?.value ?? const <UserCollection>[];
    state = AsyncData<List<UserCollection>>(
      current.where((UserCollection item) => item.id != id).toList(),
    );
    ref.invalidate(collectionItemsProvider(id));
  }

  /// Removes [itemId] from [collectionId] and updates item counts.
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {
    await ref
        .read(collectionsRepositoryProvider)
        .removeItemFromCollection(
          collectionId: collectionId,
          itemId: itemId,
        );
    if (!ref.mounted) return;

    ref.invalidate(collectionItemsProvider(collectionId));
    final List<UserCollection>? current = state.asData?.value;
    if (current != null) {
      state = AsyncData<List<UserCollection>>(
        current
            .map(
              (UserCollection c) => c.id == collectionId
                  ? c.copyWith(itemCount: c.itemCount > 0 ? c.itemCount - 1 : 0)
                  : c,
            )
            .toList(),
      );
    }
  }
}

/// Exposes [CollectionsController] to the Collections presentation layer.
final collectionsControllerProvider =
    AsyncNotifierProvider<CollectionsController, List<UserCollection>>(
  CollectionsController.new,
  retry: (int retryCount, Object error) => null,
);
