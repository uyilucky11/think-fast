/// Spacing, radius and layout tokens.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double radiusSm = 12;
  static const double radiusMd = 18;
  static const double radiusLg = 28;

  /// Content never grows wider than this, so the layout stays comfortable on
  /// tablets and in landscape.
  static const double maxContentWidth = 480;
}
