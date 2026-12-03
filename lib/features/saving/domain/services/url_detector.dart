import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:savebox/core/constants/social_platform.dart';

/// Normalized URL, detected [SocialPlatform], and deterministic SHA-256 hash.
@immutable
class CanonicalUrlResult {
  const CanonicalUrlResult({
    required this.sourceUrl,
    required this.canonicalUrl,
    required this.canonicalUrlHash,
    required this.platform,
  });

  final String sourceUrl;
  final String canonicalUrl;
  final String canonicalUrlHash;
  final SocialPlatform platform;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanonicalUrlResult &&
          runtimeType == other.runtimeType &&
          sourceUrl == other.sourceUrl &&
          canonicalUrl == other.canonicalUrl &&
          canonicalUrlHash == other.canonicalUrlHash &&
          platform == other.platform;

  @override
  int get hashCode =>
      Object.hash(sourceUrl, canonicalUrl, canonicalUrlHash, platform);
}

/// Extracts, classifies, canonicalizes, and hashes shared HTTP(S) URLs.
///
/// Canonicalization rules mirror `backend/app/services/url_canonicalizer.py`
/// so client-side previews and deduplication hashes match the backend 1:1.
class UrlDetector {
  const UrlDetector._();

  static final RegExp _urlPattern = RegExp(
    r'''https?://[^\s<>\]\)"']+''',
    caseSensitive: false,
  );

  static const Set<String> _trailingPunctuation = <String>{
    '.',
    ',',
    '!',
    '?',
    ';',
    ':',
    ')',
    ']',
    '}',
    '"',
    "'",
  };

  static const Set<String> _trackingParams = <String>{
    'fbclid',
    'gclid',
    'dclid',
    'yclid',
    'mc_cid',
    'mc_eid',
    'igshid',
    'igsh',
    'si',
    'feature',
    'ref',
    'ref_src',
    'ref_url',
    's',
    'share_id',
    'app',
    '_branch_match_id',
    '_branch_referrer',
  };

  static const Map<SocialPlatform, Set<String>> _platformTrackingParams =
      <SocialPlatform, Set<String>>{
    SocialPlatform.x: <String>{'t', 's'},
  };

  /// Extracts the first HTTP or HTTPS URL from [rawText].
  ///
  /// Throws a [FormatException] if no valid HTTP(S) URL is found.
  static String extractFirstUrl(String rawText) {
    final String? extracted = tryExtractFirstUrl(rawText);
    if (extracted == null) {
      throw const FormatException(
        'No valid HTTP or HTTPS URL found in shared text.',
      );
    }
    return extracted;
  }

  /// Attempts to extract the first HTTP or HTTPS URL from [rawText].
  ///
  /// Returns `null` when [rawText] contains no valid HTTP(S) URL.
  static String? tryExtractFirstUrl(String rawText) {
    final RegExpMatch? match = _urlPattern.firstMatch(rawText.trim());
    if (match == null) {
      return null;
    }
    String candidate = match.group(0)!;
    while (candidate.isNotEmpty &&
        _trailingPunctuation.contains(candidate[candidate.length - 1])) {
      candidate = candidate.substring(0, candidate.length - 1);
    }
    final Uri? parsed = Uri.tryParse(candidate);
    if (parsed == null || parsed.host.isEmpty) {
      return null;
    }
    return candidate;
  }

  /// Detects the [SocialPlatform] from a [url] hostname.
  static SocialPlatform detectPlatform(String url) {
    final Uri? parsed = Uri.tryParse(url.trim());
    if (parsed == null) {
      return SocialPlatform.website;
    }

    String host = _stripTrailingDots(parsed.host.toLowerCase());
    if (host.startsWith('www.')) {
      host = host.substring(4);
    }
    if (host.isEmpty) {
      return SocialPlatform.website;
    }

    if (_matchesDomain(host, 'instagram.com') ||
        _matchesDomain(host, 'instagr.am')) {
      return SocialPlatform.instagram;
    }
    if (_matchesDomain(host, 'youtube.com') ||
        _matchesDomain(host, 'youtu.be') ||
        _matchesDomain(host, 'youtube-nocookie.com')) {
      return SocialPlatform.youtube;
    }
    if (_matchesDomain(host, 'facebook.com') ||
        _matchesDomain(host, 'fb.watch') ||
        _matchesDomain(host, 'fb.com')) {
      return SocialPlatform.facebook;
    }
    if (_matchesDomain(host, 'threads.net') ||
        _matchesDomain(host, 'threads.com')) {
      return SocialPlatform.threads;
    }
    if (_matchesDomain(host, 'pin.it') ||
        host == 'pinterest' ||
        '.$host.'.contains('.pinterest.')) {
      return SocialPlatform.pinterest;
    }
    if (_matchesDomain(host, 'x.com') ||
        _matchesDomain(host, 'twitter.com') ||
        _matchesDomain(host, 't.co')) {
      return SocialPlatform.x;
    }
    return SocialPlatform.website;
  }

  /// Normalizes the first URL in [rawText], strips tracking parameters, and
  /// computes a deterministic SHA-256 [CanonicalUrlResult.canonicalUrlHash].
  static CanonicalUrlResult canonicalize(String rawText) {
    final String sourceUrl = extractFirstUrl(rawText);
    final Uri parsed = Uri.parse(sourceUrl);
    final String scheme = parsed.scheme.toLowerCase();
    String host = _stripTrailingDots(parsed.host.toLowerCase());
    int? port = parsed.hasPort ? parsed.port : null;

    if ((scheme == 'http' && port == 80) ||
        (scheme == 'https' && port == 443)) {
      port = null;
    }

    final SocialPlatform platform = detectPlatform(sourceUrl);
    String path = parsed.path.isEmpty ? '/' : parsed.path;
    List<MapEntry<String, String>> queryPairs = _parseQueryPairs(parsed.query)
        .where(
          (MapEntry<String, String> pair) =>
              !_isTrackingParam(pair.key, platform),
        )
        .toList();

    if (platform == SocialPlatform.youtube) {
      final String trimmedPath = _trimSlashes(path);
      if (host == 'youtu.be' && trimmedPath.isNotEmpty) {
        final String videoId = trimmedPath.split('/').first;
        host = 'www.youtube.com';
        path = '/watch';
        queryPairs = <MapEntry<String, String>>[
          MapEntry<String, String>('v', videoId),
          ...queryPairs.where((MapEntry<String, String> p) => p.key != 'v'),
        ];
      } else if (_matchesDomain(host, 'youtube.com') &&
          path.startsWith('/shorts/')) {
        final List<String> parts = trimmedPath.split('/');
        if (parts.length >= 2 && parts[1].isNotEmpty) {
          host = 'www.youtube.com';
          path = '/watch';
          queryPairs = <MapEntry<String, String>>[
            MapEntry<String, String>('v', parts[1]),
            ...queryPairs.where((MapEntry<String, String> p) => p.key != 'v'),
          ];
        }
      } else if (host == 'm.youtube.com' || host == 'youtube.com') {
        host = 'www.youtube.com';
      }
    } else if (platform == SocialPlatform.x &&
        (host == 'twitter.com' || host.endsWith('.twitter.com'))) {
      host = 'x.com';
    }

    if (path != '/' && path.endsWith('/')) {
      path = _stripTrailingSlashes(path);
    }

    queryPairs.sort((MapEntry<String, String> a, MapEntry<String, String> b) {
      final int keyCompare = a.key.compareTo(b.key);
      return keyCompare != 0 ? keyCompare : a.value.compareTo(b.value);
    });

    final String canonicalQuery = queryPairs
        .map(
          (MapEntry<String, String> pair) =>
              '${Uri.encodeQueryComponent(pair.key)}=${Uri.encodeQueryComponent(pair.value)}',
        )
        .join('&');
    final String netloc = port != null ? '$host:$port' : host;
    final String canonicalUrl = canonicalQuery.isEmpty
        ? '$scheme://$netloc$path'
        : '$scheme://$netloc$path?$canonicalQuery';
    final String canonicalUrlHash =
        sha256.convert(utf8.encode(canonicalUrl)).toString();

    return CanonicalUrlResult(
      sourceUrl: sourceUrl,
      canonicalUrl: canonicalUrl,
      canonicalUrlHash: canonicalUrlHash,
      platform: platform,
    );
  }

  /// Attempts [canonicalize] and returns `null` when [rawText] lacks a valid URL.
  static CanonicalUrlResult? tryCanonicalize(String rawText) {
    final String? extracted = tryExtractFirstUrl(rawText);
    if (extracted == null) {
      return null;
    }
    try {
      return canonicalize(extracted);
    } on FormatException {
      return null;
    }
  }

  static bool _matchesDomain(String host, String domain) =>
      host == domain || host.endsWith('.$domain');

  static bool _isTrackingParam(String key, SocialPlatform platform) {
    final String lowered = key.toLowerCase();
    if (_trackingParams.contains(lowered)) {
      return true;
    }
    if ((_platformTrackingParams[platform] ?? const <String>{})
        .contains(lowered)) {
      return true;
    }
    return lowered.startsWith('utm_');
  }

  static String _stripTrailingDots(String value) {
    int end = value.length;
    while (end > 0 && value[end - 1] == '.') {
      end--;
    }
    return value.substring(0, end);
  }

  static String _stripTrailingSlashes(String value) {
    int end = value.length;
    while (end > 0 && value[end - 1] == '/') {
      end--;
    }
    return end == 0 ? '/' : value.substring(0, end);
  }

  static String _trimSlashes(String value) {
    int start = 0;
    int end = value.length;
    while (start < end && value[start] == '/') {
      start++;
    }
    while (end > start && value[end - 1] == '/') {
      end--;
    }
    return value.substring(start, end);
  }

  /// Mirrors Python `urllib.parse.parse_qsl(query, keep_blank_values=False)`.
  static List<MapEntry<String, String>> _parseQueryPairs(String rawQuery) {
    if (rawQuery.isEmpty) {
      return const <MapEntry<String, String>>[];
    }
    final List<MapEntry<String, String>> pairs = <MapEntry<String, String>>[];
    for (final String segment in rawQuery.split('&')) {
      if (segment.isEmpty) {
        continue;
      }
      final int eqIndex = segment.indexOf('=');
      if (eqIndex <= 0) {
        // Without `=`, value is empty; with keep_blank_values=False it is omitted.
        // Same if key itself is empty (`=value`). Wait: in Python parse_qsl("=foo"),
        // name is "", value is "foo" which IS kept if name_value[0] or name_value[1].
        if (eqIndex < 0) {
          continue;
        }
      }
      final String rawKey = segment.substring(0, eqIndex);
      final String rawValue = segment.substring(eqIndex + 1);
      if (rawValue.isEmpty) {
        continue;
      }
      pairs.add(
        MapEntry<String, String>(
          Uri.decodeQueryComponent(rawKey),
          Uri.decodeQueryComponent(rawValue),
        ),
      );
    }
    return pairs;
  }
}
