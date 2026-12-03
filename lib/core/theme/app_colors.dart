import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for the SAVEBOX design system.
abstract final class AppColors {
  // Brand & Accent
  static const Color primaryLight = Color(0xFF3B5BDB);
  static const Color onPrimaryLight = Color(0xFFFFFFFF);
  static const Color primaryContainerLight = Color(0xFFE8EDFF);
  static const Color onPrimaryContainerLight = Color(0xFF142466);

  static const Color primaryDark = Color(0xFF748FFC);
  static const Color onPrimaryDark = Color(0xFF0B1437);
  static const Color primaryContainerDark = Color(0xFF21316E);
  static const Color onPrimaryContainerDark = Color(0xFFE0E7FF);

  static const Color secondaryLight = Color(0xFF0CA678);
  static const Color onSecondaryLight = Color(0xFFFFFFFF);
  static const Color secondaryContainerLight = Color(0xFFD9F7EC);
  static const Color onSecondaryContainerLight = Color(0xFF053D2C);

  static const Color secondaryDark = Color(0xFF38D9A9);
  static const Color onSecondaryDark = Color(0xFF032B1E);
  static const Color secondaryContainerDark = Color(0xFF0A4D38);
  static const Color onSecondaryContainerDark = Color(0xFFC9F7E8);

  // Light Surfaces & Text
  static const Color canvasLight = Color(0xFFF8F9FC);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceSubtleLight = Color(0xFFF1F5F9);
  static const Color borderLight = Color(0xFFE2E8F0);
  static const Color textPrimaryLight = Color(0xFF0F172A);
  static const Color textSecondaryLight = Color(0xFF475569);

  // Dark Surfaces & Text
  static const Color canvasDark = Color(0xFF0B1020);
  static const Color surfaceDark = Color(0xFF131B2E);
  static const Color surfaceSubtleDark = Color(0xFF1C2742);
  static const Color borderDark = Color(0xFF273554);
  static const Color textPrimaryDark = Color(0xFFF1F5F9);
  static const Color textSecondaryDark = Color(0xFF94A3B8);

  // Status Colors
  static const Color success = Color(0xFF12B886);
  static const Color warning = Color(0xFFF59F00);
  static const Color errorLight = Color(0xFFE03131);
  static const Color errorDark = Color(0xFFFF6B6B);
}
