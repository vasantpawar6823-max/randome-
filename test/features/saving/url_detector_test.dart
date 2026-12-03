import 'package:flutter_test/flutter_test.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/services/url_detector.dart';

void main() {
  group('UrlDetector.extractFirstUrl', () {
    test('extracts first HTTP/HTTPS URL and strips trailing punctuation', () {
      const String raw =
          'Check out this reel! https://www.instagram.com/reel/C8abc123/?igsh=xyz).';
      expect(
        UrlDetector.extractFirstUrl(raw),
        'https://www.instagram.com/reel/C8abc123/?igsh=xyz',
      );
    });

    test('throws FormatException when no HTTP(S) URL exists', () {
      expect(
        () => UrlDetector.extractFirstUrl('hello world without a link'),
        throwsA(isA<FormatException>()),
      );
      expect(
        UrlDetector.tryExtractFirstUrl('ftp://files.example.com/archive.zip'),
        isNull,
      );
    });
  });

  group('UrlDetector.detectPlatform', () {
    final Map<String, SocialPlatform> cases = <String, SocialPlatform>{
      'https://www.instagram.com/p/abc/': SocialPlatform.instagram,
      'https://instagr.am/p/abc': SocialPlatform.instagram,
      'https://youtu.be/dQw4w9WgXcQ': SocialPlatform.youtube,
      'https://m.youtube.com/watch?v=dQw4w9WgXcQ': SocialPlatform.youtube,
      'https://fb.watch/xyz123/': SocialPlatform.facebook,
      'https://www.threads.net/@user/post/123': SocialPlatform.threads,
      'https://www.threads.com/@user/post/123': SocialPlatform.threads,
      'https://in.pinterest.com/pin/12345/': SocialPlatform.pinterest,
      'https://pin.it/abcde': SocialPlatform.pinterest,
      'https://x.com/flutterdev/status/123': SocialPlatform.x,
      'https://twitter.com/flutterdev/status/123': SocialPlatform.x,
      'https://dart.dev/guides': SocialPlatform.website,
    };

    for (final MapEntry<String, SocialPlatform> entry in cases.entries) {
      test('detects ${entry.value.id} for ${entry.key}', () {
        expect(UrlDetector.detectPlatform(entry.key), entry.value);
      });
    }
  });

  group('UrlDetector.canonicalize', () {
    test('strips tracking params, normalizes YouTube variants, and matches backend SHA-256 hash', () {
      final CanonicalUrlResult a = UrlDetector.canonicalize(
        'https://youtu.be/dQw4w9WgXcQ?si=track123&t=42',
      );
      final CanonicalUrlResult b = UrlDetector.canonicalize(
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=42&utm_source=share#player',
      );
      final CanonicalUrlResult c = UrlDetector.canonicalize(
        'https://www.youtube.com/shorts/dQw4w9WgXcQ?t=42&feature=share',
      );

      expect(
        a.canonicalUrl,
        'https://www.youtube.com/watch?t=42&v=dQw4w9WgXcQ',
      );
      expect(a.canonicalUrl, b.canonicalUrl);
      expect(a.canonicalUrl, c.canonicalUrl);
      expect(
        a.canonicalUrlHash,
        'c63c18dae0d04657de5abf20aac8f3f8c7fe3761a62dd69d71ab3b7453a5815c',
      );
      expect(a.canonicalUrlHash, b.canonicalUrlHash);
      expect(a.canonicalUrlHash, c.canonicalUrlHash);
      expect(a.platform, SocialPlatform.youtube);
    });

    test('normalizes twitter.com, strips X tracking params including t and s, and preserves YouTube t timestamp', () {
      final CanonicalUrlResult first = UrlDetector.canonicalize(
        'https://twitter.com/user/status/999/?s=20&t=abc&fbclid=abc&gclid=1&igshid=2&ref=home&ref_src=twsrc&share_id=xyz&utm_medium=social',
      );
      final CanonicalUrlResult second = UrlDetector.canonicalize(
        'https://x.com/user/status/999',
      );
      final CanonicalUrlResult youtube = UrlDetector.canonicalize(
        'https://youtu.be/dQw4w9WgXcQ?si=track123&t=42',
      );

      expect(first.canonicalUrl, 'https://x.com/user/status/999');
      expect(first.canonicalUrl, second.canonicalUrl);
      expect(
        first.canonicalUrlHash,
        '3c64751239802e9a0ba561cf393cdc4a60170ba02a2f96addb69617fad97e172',
      );
      expect(first.canonicalUrlHash, second.canonicalUrlHash);
      expect(first.platform, SocialPlatform.x);
      expect(
        youtube.canonicalUrl,
        'https://www.youtube.com/watch?t=42&v=dQw4w9WgXcQ',
      );
    });

    test('strips default ports and blank query values deterministically', () {
      final CanonicalUrlResult result = UrlDetector.canonicalize(
        'HTTPS://Example.COM:443/article/?b=2&empty=&a=1&utm_campaign=launch',
      );
      expect(result.canonicalUrl, 'https://example.com/article?a=1&b=2');
      expect(result.platform, SocialPlatform.website);
    });
  });

  group('SaveIngestResult', () {
    test('supports value equality and hashCode', () {
      final SavedItem item = SavedItem(
        id: 'item-1',
        userId: 'user-1',
        sourceUrl: 'https://dart.dev',
        platform: SocialPlatform.website,
        title: 'Dart',
        savedAt: DateTime.utc(2026, 12, 1),
      );
      final SaveIngestResult first = SaveIngestResult(
        item: item,
        isDuplicate: false,
        extractionStatus: 'complete',
      );
      final SaveIngestResult second = SaveIngestResult(
        item: item,
        isDuplicate: false,
        extractionStatus: 'complete',
      );
      final SaveIngestResult different = SaveIngestResult(
        item: item,
        isDuplicate: true,
        extractionStatus: 'duplicate',
      );

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(different));
    });
  });
}
