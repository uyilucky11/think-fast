import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/features/settings/data/settings_repository.dart';
import 'package:think_fast/features/settings/domain/app_settings.dart';

import '../../helpers/test_storage.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await initTestHive());
  tearDown(() => disposeTestHive(dir));

  test('returns defaults when nothing is stored', () async {
    final box = await Hive.openBox<dynamic>('settings');
    expect(SettingsRepository(box).load(), AppSettings.defaults);
  });

  test('persists settings to disk across box reopen', () async {
    var box = await Hive.openBox<dynamic>('settings');
    await SettingsRepository(box)
        .save(const AppSettings(soundEnabled: false, hapticsEnabled: false));
    await box.close();

    box = await Hive.openBox<dynamic>('settings');
    expect(
      SettingsRepository(box).load(),
      const AppSettings(soundEnabled: false, hapticsEnabled: false),
    );
  });

  test(
    'falls back to defaults when stored values have the wrong type',
    () async {
      final box = await Hive.openBox<dynamic>('settings');
      await box.putAll({'sound_enabled': 'yes', 'haptics_enabled': 1});

      expect(SettingsRepository(box).load(), AppSettings.defaults);
    },
  );
}
