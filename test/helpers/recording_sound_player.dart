import 'package:think_fast/core/audio/game_sound.dart';
import 'package:think_fast/core/audio/sound_player.dart';

/// Records every sound the app asks for instead of playing it.
class RecordingSoundPlayer implements SoundPlayer {
  final List<GameSound> played = [];
  int warmUps = 0;

  @override
  Future<void> warmUp() async => warmUps++;

  @override
  void play(GameSound sound) => played.add(sound);

  @override
  Future<void> dispose() async {}
}
