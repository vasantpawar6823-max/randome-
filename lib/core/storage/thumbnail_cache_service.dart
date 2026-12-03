import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

/// Function returning the root directory used for offline thumbnail caching.
typedef CacheDirectoryResolver = Future<Directory> Function();

/// Downloads and caches remote item thumbnails locally on device storage.
class ThumbnailCacheService {
  ThumbnailCacheService({
    required this._database,
    http.Client? httpClient,
    CacheDirectoryResolver? directoryResolver,
    this.maxBytes = 5 * 1024 * 1024,
    this.requestTimeout = const Duration(seconds: 12),
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _directoryResolver = directoryResolver ?? getApplicationSupportDirectory;

  final SaveboxDatabase _database;
  final http.Client _httpClient;
  final bool _ownsClient;
  final CacheDirectoryResolver _directoryResolver;
  final int maxBytes;
  final Duration requestTimeout;

  static const Map<String, String> _allowedMimeExts = <String, String>{
    'image/jpeg': 'jpg',
    'image/jpg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'image/gif': 'gif',
  };

  /// Releases the internally constructed HTTP client, if any.
  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// Ensures [item]'s thumbnail is cached locally when [item.thumbnailUrl] is HTTP(S).
  ///
  /// Returns the cached local file path, or `null` if unavailable/skipped.
  Future<String?> cacheThumbnailForItem(SavedItem item) async {
    final String? rawUrl = item.thumbnailUrl?.trim();
    if (rawUrl == null || rawUrl.isEmpty) {
      return null;
    }

    final Uri? uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }

    try {
      final Directory root = await _directoryResolver();
      final Directory thumbDir = Directory(p.join(root.path, 'thumbnails'));
      if (!thumbDir.existsSync()) {
        await thumbDir.create(recursive: true);
      }

      // Skip download if an existing cached file for this item is present.
      for (final String ext in _allowedMimeExts.values.toSet()) {
        final File existing = File(p.join(thumbDir.path, '${item.id}.$ext'));
        if (existing.existsSync() && existing.lengthSync() > 0) {
          await _database.setLocalThumbnailPath(item.id, existing.path);
          return existing.path;
        }
      }

      final http.Response response =
          await _httpClient.get(uri).timeout(requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final String contentType = (response.headers['content-type'] ?? '')
          .split(';')
          .first
          .trim()
          .toLowerCase();
      final String? ext = _allowedMimeExts[contentType];
      if (ext == null) {
        return null;
      }
      if (response.bodyBytes.isEmpty || response.bodyBytes.length > maxBytes) {
        return null;
      }

      final File targetFile = File(p.join(thumbDir.path, '${item.id}.$ext'));
      await targetFile.writeAsBytes(response.bodyBytes, flush: true);
      await _database.setLocalThumbnailPath(item.id, targetFile.path);
      return targetFile.path;
    } catch (_) {
      return null;
    }
  }
}
