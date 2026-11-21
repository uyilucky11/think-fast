import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path_provider/path_provider.dart';

/// Names of every Hive box the app uses. Add new boxes here so they are
/// opened once at start-up.
abstract final class StorageBoxes {
  static const String settings = 'settings';
  static const String questionHistory = 'question_history';
  static const String stats = 'stats';

  static const List<String> all = [settings, questionHistory, stats];
}

/// Opens Hive and every box in [StorageBoxes.all].
///
/// Must be awaited before `runApp` so that synchronous reads work everywhere
/// in the app and gameplay never waits on storage.
abstract final class LocalStorage {
  static AppLifecycleListener? _lifecycleListener;

  static Future<void> init() async {
    // On web Hive uses IndexedDB and needs no directory.
    if (!kIsWeb) {
      final dir = await getApplicationSupportDirectory();
      Hive.init(dir.path);
    }

    for (final name in StorageBoxes.all) {
      await Hive.openBox<dynamic>(name);
    }

    // Make sure pending writes reach disk before Android may kill the
    // backgrounded process.
    _lifecycleListener ??= AppLifecycleListener(onPause: _flushAll);
  }

  static Future<void> _flushAll() async {
    for (final name in StorageBoxes.all) {
      if (Hive.isBoxOpen(name)) await Hive.box<dynamic>(name).flush();
    }
  }
}

/// The opened settings box. Overridden in `main` (and in tests) with a real
/// box; reading it without an override is a programming error.
final settingsBoxProvider = Provider<Box<dynamic>>(
  (ref) => throw UnimplementedError(
    'settingsBoxProvider must be overridden with an opened Hive box.',
  ),
);

/// The opened box holding recently seen question ids.
final questionHistoryBoxProvider = Provider<Box<dynamic>>(
  (ref) => throw UnimplementedError(
    'questionHistoryBoxProvider must be overridden with an opened Hive box.',
  ),
);

/// The opened box holding the player's records (best score, games played).
final statsBoxProvider = Provider<Box<dynamic>>(
  (ref) => throw UnimplementedError(
    'statsBoxProvider must be overridden with an opened Hive box.',
  ),
);
