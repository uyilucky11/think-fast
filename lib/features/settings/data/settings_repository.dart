import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/storage/local_storage.dart';
import '../domain/app_settings.dart';

/// Reads and writes [AppSettings] in a local Hive box. Works fully offline.
class SettingsRepository {
  SettingsRepository(this._box);

  final Box<dynamic> _box;

  static const String _soundKey = 'sound_enabled';
  static const String _hapticsKey = 'haptics_enabled';

  AppSettings load() {
    return AppSettings(
      soundEnabled: _readBool(_soundKey, AppSettings.defaults.soundEnabled),
      hapticsEnabled: _readBool(
        _hapticsKey,
        AppSettings.defaults.hapticsEnabled,
      ),
    );
  }

  Future<void> save(AppSettings settings) async {
    await _box.putAll(<String, Object>{
      _soundKey: settings.soundEnabled,
      _hapticsKey: settings.hapticsEnabled,
    });
  }

  /// Falls back to [fallback] if the stored value is missing or corrupted
  /// (e.g. written by an older app version with a different type).
  bool _readBool(String key, bool fallback) {
    final value = _box.get(key);
    return value is bool ? value : fallback;
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(settingsBoxProvider)),
);
