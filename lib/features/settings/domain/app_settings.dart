/// User preferences. Immutable; use [copyWith] to change values.
class AppSettings {
  const AppSettings({this.soundEnabled = true, this.hapticsEnabled = true});

  final bool soundEnabled;
  final bool hapticsEnabled;

  static const AppSettings defaults = AppSettings();

  AppSettings copyWith({bool? soundEnabled, bool? hapticsEnabled}) {
    return AppSettings(
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          other.soundEnabled == soundEnabled &&
          other.hapticsEnabled == hapticsEnabled;

  @override
  int get hashCode => Object.hash(soundEnabled, hapticsEnabled);

  @override
  String toString() =>
      'AppSettings(soundEnabled: $soundEnabled, hapticsEnabled: $hapticsEnabled)';
}
