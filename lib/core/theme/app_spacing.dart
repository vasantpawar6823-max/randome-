import 'package:material_ui/material_ui.dart';

/// Standardized spacing, sizing, and corner radius tokens for SAVEBOX.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const EdgeInsets pagePadding = EdgeInsets.symmetric(
    horizontal: md,
    vertical: md,
  );
  static const EdgeInsets cardPadding = EdgeInsets.all(md);
}

/// Standardized corner radii across cards, chips, inputs, and sheets.
abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 14;
  static const double lg = 20;
  static const double pill = 999;

  static final BorderRadius card = BorderRadius.circular(md);
  static final BorderRadius sheet = BorderRadius.circular(lg);
  static final BorderRadius chip = BorderRadius.circular(pill);
}
