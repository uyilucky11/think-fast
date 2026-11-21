import 'package:material_ui/material_ui.dart';

/// Design tokens for colour. Widgets should use these (or the theme's
/// [ColorScheme]) rather than hardcoding colour values.
abstract final class AppColors {
  // Surfaces
  static const Color background = Color(0xFF0B0E2A);
  static const Color backgroundDeep = Color(0xFF05061A);
  static const Color surface = Color(0xFF161A3D);
  static const Color surfaceHigh = Color(0xFF20255A);
  static const Color outline = Color(0xFF2E3470);

  // Brand
  static const Color primary = Color(0xFF7C4DFF); // electric violet
  static const Color primaryDark = Color(0xFF5B2EE6);
  static const Color accent = Color(0xFF00E5FF); // neon cyan
  static const Color highlight = Color(0xFFFFC400); // timer / gold

  // Feedback
  static const Color success = Color(0xFF00E676);
  static const Color error = Color(0xFFFF5252);

  // Text
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB4B8E0);
  static const Color textDisabled = Color(0xFF6B70A0);

  // Gradients
  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [background, backgroundDeep],
  );

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primary, primaryDark],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, primary],
  );
}
