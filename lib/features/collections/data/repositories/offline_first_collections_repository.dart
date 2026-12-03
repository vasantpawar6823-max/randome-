import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/features/collections/data/repositories/supabase_collections_repository.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/domain/repositories/collections_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

/// Offline-first [CollectionsRepository] caching collections & memberships
/// in Drift SQLite and queuing failed writes in [SyncOutbox].
class OfflineFirstCollectionsRepository implements CollectionsRepository {
  OfflineFirstCollectionsRepository({
    required this._remote,
    required this._database,
    required this._userId,
    this._onOfflineFallback,
  });

  final CollectionsRepository _remote;
  final SaveboxDatabase _database;
  final String _userId;
  final void Function(String error)? _onOfflineFallback;

  @override
  Future<List<UserCollection>> fetchCollections() async {
    try {
      final List<UserCollection> remoteCollections =
          await _remote.fetchCollections();
      await _database.cacheRemoteCollections(
        _userId,
        remoteCollections,
        pruneMissing: true,
      );
      return remoteCollections;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        return _database.fetchLocalCollections(_userId);
      }
      rethrow;
    }
  }

  @override
  Future<UserCollection?> fetchCollectionById(String id) async {
    try {
      final UserCollection? remote = await _remote.fetchCollectionById(id);
      if (remote != null) {
        await _database.upsertLocalCollection(remote);
      }
      return remote;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        final List<UserCollection> local =
            await _database.fetchLocalCollections(_userId);
        for (final UserCollection col in local) {
          if (col.id == id) return col;
        }
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<UserCollection> createCollection({
    required String name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    try {
      final UserCollection created = await _remote.createCollection(
        name: name,
        description: description,
        iconName: iconName,
        colorHex: colorHex,
      );
      await _database.upsertLocalCollection(created, syncDirty: false);
      return created;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        final DateTime now = DateTime.now().toUtc();
        final String tempId = 'local-${now.microsecondsSinceEpoch}';
        final UserCollection localCol = UserCollection(
          id: tempId,
          userId: _userId,
          name: name.trim(),
          description: description?.trim(),
          iconName: iconName,
          colorHex: colorHex,
          itemCount: 0,
          createdAt: now,
          updatedAt: now,
        );
        await _database.upsertLocalCollection(localCol, syncDirty: true);
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'collection',
          entityId: tempId,
          operation: 'create',
          payload: <String, dynamic>{
            'name': localCol.name,
            'description': localCol.description,
            'icon_name': iconName,
            'color_hex': colorHex,
          },
        );
        _onOfflineFallback?.call(error.toString());
        return localCol;
      }
      rethrow;
    }
  }

  @override
  Future<UserCollection> updateCollection({
    required String id,
    String? name,
    String? description,
    String? iconName,
    String? colorHex,
  }) async {
    try {
      final UserCollection updated = await _remote.updateCollection(
        id: id,
        name: name,
        description: description,
        iconName: iconName,
        colorHex: colorHex,
      );
      await _database.upsertLocalCollection(updated, syncDirty: false);
      return updated;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        final List<UserCollection> local =
            await _database.fetchLocalCollections(_userId);
        final UserCollection existing = local.firstWhere(
          (UserCollection c) => c.id == id,
          orElse: () => UserCollection(
            id: id,
            userId: _userId,
            name: name ?? 'Collection',
            createdAt: DateTime.now().toUtc(),
          ),
        );
        final UserCollection optimistic = existing.copyWith(
          name: name?.trim() ?? existing.name,
          description: description?.trim() ?? existing.description,
          iconName: iconName ?? existing.iconName,
          colorHex: colorHex ?? existing.colorHex,
          updatedAt: DateTime.now().toUtc(),
        );
        await _database.upsertLocalCollection(optimistic, syncDirty: true);
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'collection',
          entityId: id,
          operation: 'update',
          payload: <String, dynamic>{
            'name': name,
            'description': description,
            'icon_name': iconName,
            'color_hex': colorHex,
          },
        );
        _onOfflineFallback?.call(error.toString());
        return optimistic;
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteCollection(String id) async {
    await _database.deleteLocalCollection(id, soft: true);
    try {
      await _remote.deleteCollection(id);
      await _database.deleteLocalCollection(id, soft: false);
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'collection',
          entityId: id,
          operation: 'delete',
          payload: const <String, dynamic>{},
        );
        _onOfflineFallback?.call(error.toString());
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> addItemToCollection({
    required String collectionId,
    required String itemId,
  }) async {
    await _database.setLocalCollectionMembership(
      userId: _userId,
      collectionId: collectionId,
      itemId: itemId,
      present: true,
      syncDirty: true,
    );
    try {
      await _remote.addItemToCollection(
        collectionId: collectionId,
        itemId: itemId,
      );
      await _database.setLocalCollectionMembership(
        userId: _userId,
        collectionId: collectionId,
        itemId: itemId,
        present: true,
        syncDirty: false,
      );
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'collection_item',
          entityId: '$collectionId::$itemId',
          operation: 'attach',
          payload: <String, dynamic>{
            'collection_id': collectionId,
            'item_id': itemId,
          },
        );
        _onOfflineFallback?.call(error.toString());
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> removeItemFromCollection({
    required String collectionId,
    required String itemId,
  }) async {
    await _database.setLocalCollectionMembership(
      userId: _userId,
      collectionId: collectionId,
      itemId: itemId,
      present: false,
      syncDirty: true,
    );
    try {
      await _remote.removeItemFromCollection(
        collectionId: collectionId,
        itemId: itemId,
      );
      await _database.setLocalCollectionMembership(
        userId: _userId,
        collectionId: collectionId,
        itemId: itemId,
        present: false,
        syncDirty: false,
      );
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        await _database.enqueueOutbox(
          userId: _userId,
          entityType: 'collection_item',
          entityId: '$collectionId::$itemId',
          operation: 'detach',
          payload: <String, dynamic>{
            'collection_id': collectionId,
            'item_id': itemId,
          },
        );
        _onOfflineFallback?.call(error.toString());
        return;
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> fetchItemCollectionIds(String itemId) async {
    try {
      final List<String> remote = await _remote.fetchItemCollectionIds(itemId);
      return remote;
    } catch (error) {
      if (_isRecoverableOfflineError(error)) {
        _onOfflineFallback?.call(error.toString());
        final Set<String> localIds =
            await _database.fetchLocalItemCollectionIds(_userId, itemId);
        return localIds.toList();
      }
      rethrow;
    }
  }

  /// Reads items belonging to [collectionId] using local SQLite when offline.
  Future<List<SavedItem>> fetchLocalItemsForCollection(String collectionId) {
    return _database.fetchLocalItemsInCollection(_userId, collectionId);
  }

  static bool _isRecoverableOfflineError(Object error) {
    if (error is CollectionsConfigurationException) {
      return false;
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is AuthRetryableFetchException) {
      return true;
    }
    if (error is CollectionsFailureException || error is PostgrestException) {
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
