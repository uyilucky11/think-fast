import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/settings/application/settings_controller.dart';
import 'game_sound.dart';
import 'sound_player.dart';

/// Things that happen in the game which the player should hear and feel.
enum FeedbackEvent {
  tap(GameSound.tap, _Haptic.light),
  correct(GameSound.correct, _Haptic.light),
  wrong(GameSound.wrong, _Haptic.heavy),
  timeout(GameSound.wrong, _Haptic.heavy),
  tick(GameSound.tick, _Haptic.selection),
  countdown(GameSound.countdown, _Haptic.selection),
  go(GameSound.go, _Haptic.medium),
  combo(GameSound.combo, _Haptic.medium),
  gameOver(GameSound.gameOver, _Haptic.heavy),
  celebrate(GameSound.celebrate, _Haptic.medium);

  const FeedbackEvent(this.sound, this._haptic);

  final GameSound sound;
  final _Haptic _haptic;
}

enum _Haptic { selection, light, medium, heavy }

/// Plays the sound and haptic for a [FeedbackEvent], honouring the player's
/// sound and vibration settings.
class GameFeedback {
  GameFeedback(this._ref);

  final Ref _ref;

  void emit(FeedbackEvent event) {
    final settings = _ref.read(settingsControllerProvider);
    if (settings.soundEnabled) {
      _ref.read(soundPlayerProvider).play(event.sound);
    }
    if (settings.hapticsEnabled) {
      switch (event._haptic) {
        case _Haptic.selection:
          HapticFeedback.selectionClick();
        case _Haptic.light:
          HapticFeedback.lightImpact();
        case _Haptic.medium:
          HapticFeedback.mediumImpact();
        case _Haptic.heavy:
          HapticFeedback.heavyImpact();
      }
    }
  }
}

final gameFeedbackProvider = Provider<GameFeedback>(GameFeedback.new);
