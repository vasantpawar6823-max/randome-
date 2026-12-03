import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/storage/thumbnail_cache_service.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

void main() {
  late SaveboxDatabase db;
  late Directory tempDir;

  setUp(() async {
    db = SaveboxDatabase(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('savebox_thumb_test_');
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('downloads thumbnail once and updates localThumbnailPath in Drift', () async {
    int fetchCount = 0;
    final MockClient mockHttp = MockClient((http.Request request) async {
      fetchCount++;
      return http.Response.bytes(
        <int>[137, 80, 78, 71, 13, 10, 26, 10],
        200,
        headers: const <String, String>{'content-type': 'image/png'},
      );
    });

    final SavedItem item = SavedItem(
      id: 'item-thumb-1',
      userId: 'u1',
      sourceUrl: 'https://example.com',
      platform: SocialPlatform.website,
      title: 'Cached Thumb',
      thumbnailUrl: 'https://cdn.example.com/cover.png',
      savedAt: DateTime.utc(2026, 12, 3),
    );
    await db.upsertLocalItem(item);

    final ThumbnailCacheService cacheService = ThumbnailCacheService(
      database: db,
      httpClient: mockHttp,
      directoryResolver: () async => tempDir,
    );

    final String? firstPath = await cacheService.cacheThumbnailForItem(item);
    expect(firstPath, isNotNull);
    expect(File(firstPath!).existsSync(), isTrue);
    expect(fetchCount, 1);

    final SavedItem? loaded = await db.fetchLocalItemById('u1', 'item-thumb-1');
    expect(loaded?.thumbnailUrl, firstPath);

    // Second call skips HTTP download because cached file already exists.
    final String? secondPath = await cacheService.cacheThumbnailForItem(item);
    expect(secondPath, firstPath);
    expect(fetchCount, 1);
  });
}
