/// Static, non-sensitive information about the app.
abstract final class AppInfo {
  static const String name = 'THINK FAST';
  static const String tagline = 'Challenge Your Brain. Beat the Clock.';

  /// Keep in sync with `version` in pubspec.yaml.
  static const String version = '1.0.0';

  /// How long the splash screen stays visible before moving on.
  static const Duration splashDuration = Duration(milliseconds: 2200);
}
