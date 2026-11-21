import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/settings/application/settings_controller.dart';
import 'package:think_fast/features/settings/data/settings_repository.dart';

import '../../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> box;
  late ProviderContainer container;

  setUp(() async {
    dir = await initTestHive();
    box = await Hive.openBox<dynamic>('settings');
    container = ProviderContainer(
      overrides: [settingsBoxProvider.overrideWithValue(box)],
    );
  });

  tearDown(() async {
    container.dispose();
    await disposeTestHive(dir);
  });

  test('starts with defaults on first launch', () {
    final settings = container.read(settingsControllerProvider);
    expect(settings.soundEnabled, isTrue);
    expect(settings.hapticsEnabled, isTrue);
  });

  test('toggling updates state and storage', () async {
    final controller = container.read(settingsControllerProvider.notifier);

    await controller.setSoundEnabled(false);
    await controller.setHapticsEnabled(false);

    final state = container.read(settingsControllerProvider);
    expect(state.soundEnabled, isFalse);
    expect(state.hapticsEnabled, isFalse);
    expect(SettingsRepository(box).load(), state);
  });

  test('loads previously saved settings in a new session', () async {
    await container
        .read(settingsControllerProvider.notifier)
        .setHapticsEnabled(false);

    final freshContainer = ProviderContainer(
      overrides: [settingsBoxProvider.overrideWithValue(box)],
    );
    addTearDown(freshContainer.dispose);

    expect(
      freshContainer.read(settingsControllerProvider).hapticsEnabled,
      isFalse,
    );
  });
}
