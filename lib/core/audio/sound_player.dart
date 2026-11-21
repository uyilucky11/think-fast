import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'game_sound.dart';

/// Plays short sound effects. An interface so tests (and platforms without
/// audio) can use [SilentSoundPlayer].
abstract interface class SoundPlayer {
  /// Loads sounds ahead of time so the first play has no delay.
  Future<void> warmUp();

  void play(GameSound sound);

  Future<void> dispose();
}

/// Plays nothing. Used in tests.
class SilentSoundPlayer implements SoundPlayer {
  const SilentSoundPlayer();

  @override
  Future<void> warmUp() async {}

  @override
  void play(GameSound sound) {}

  @override
  Future<void> dispose() async {}
}

/// [SoundPlayer] backed by `audioplayers`, with a small pool per sound so
/// effects can overlap (e.g. a tick while the "correct" chime plays).
class AudioplayersSoundPlayer implements SoundPlayer {
  final Map<GameSound, Future<AudioPool>> _pools = {};

  Future<AudioPool> _pool(GameSound sound) => _pools.putIfAbsent(
    sound,
    () => AudioPool.createFromAsset(path: sound.assetPath, maxPlayers: 3),
  );

  @override
  Future<void> warmUp() async {
    try {
      await Future.wait(GameSound.values.map(_pool));
    } on Object catch (error, stack) {
      _report(error, stack, 'loading sound effects');
    }
  }

  @override
  void play(GameSound sound) {
    unawaited(
      _pool(sound)
          .then((pool) => pool.start(volume: 0.8))
          .catchError((Object error, StackTrace stack) {
            // A missing or failing sound must never interrupt the game,
            // but the failure is still reported.
            _report(error, stack, 'playing ${sound.name}');
            return () async {};
          }),
    );
  }

  @override
  Future<void> dispose() async {
    final pools = await Future.wait(_pools.values);
    _pools.clear();
    for (final pool in pools) {
      await pool.dispose();
    }
  }

  static void _report(Object error, StackTrace stack, String context) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'think_fast audio',
        context: ErrorDescription(context),
        // Logged, but never shown as a red error screen.
        silent: true,
      ),
    );
  }
}

/// The app's sound player. Overridden with [SilentSoundPlayer] in tests.
final soundPlayerProvider = Provider<SoundPlayer>((ref) {
  final player = AudioplayersSoundPlayer();
  ref.onDispose(player.dispose);
  return player;
});
