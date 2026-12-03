import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';

void main() {
  group('SocialPlatform', () {
    test('exposes all expected platforms', () {
      expect(
        SocialPlatform.values.map((SocialPlatform p) => p.id),
        containsAll(<String>[
          'instagram',
          'youtube',
          'facebook',
          'threads',
          'pinterest',
          'x',
          'website',
        ]),
      );
    });

    test('fromId resolves case-insensitively and falls back to website', () {
      expect(SocialPlatform.fromId('YouTube'), SocialPlatform.youtube);
      expect(SocialPlatform.fromId(' threads '), SocialPlatform.threads);
      expect(SocialPlatform.fromId('unknown_site'), SocialPlatform.website);
      expect(SocialPlatform.fromId(null), SocialPlatform.website);
      expect(SocialPlatform.fromId(''), SocialPlatform.website);
    });

    test('adaptiveAccentColor lightens dark brand icons in dark mode', () {
      expect(
        SocialPlatform.x.adaptiveAccentColor(Brightness.light).computeLuminance(),
        lessThan(0.1),
      );
      expect(
        SocialPlatform.x.adaptiveAccentColor(Brightness.dark).computeLuminance(),
        greaterThan(0.7),
      );
      expect(
        SocialPlatform.threads
            .adaptiveAccentColor(Brightness.dark)
            .computeLuminance(),
        greaterThan(0.7),
      );
    });
  });
}
