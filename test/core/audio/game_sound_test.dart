import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/core/audio/game_sound.dart';

import '../../../tool/generate_sounds.dart' as generator;

void main() {
  test('file names are snake_case .wav', () {
    expect(GameSound.gameOver.fileName, 'game_over.wav');
    expect(GameSound.tap.assetPath, 'sounds/tap.wav');
  });

  test('pubspec bundles the sounds folder', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('assets/sounds/'));
  });

  group('every sound', () {
    final recipes = generator.recipes();

    for (final sound in GameSound.values) {
      test('${sound.name} is a valid mono 16-bit WAV, up to date', () {
        final file = File('assets/sounds/${sound.fileName}');
        expect(file.existsSync(), isTrue, reason: 'run the generator');
        final bytes = file.readAsBytesSync();
        final header = ByteData.sublistView(bytes, 0, 44);
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
        expect(header.getUint16(22, Endian.little), 1, reason: 'mono');
        expect(header.getUint32(24, Endian.little), generator.sampleRate);
        expect(header.getUint16(34, Endian.little), 16, reason: '16-bit');
        expect(
          header.getUint32(40, Endian.little),
          bytes.length - 44,
          reason: 'data chunk covers the whole file',
        );
        final seconds = (bytes.length - 44) / 2 / generator.sampleRate;
        // The end-of-game jingles may run longer than in-game effects.
        final limit =
            const {GameSound.gameOver, GameSound.celebrate}.contains(sound)
            ? 2.0
            : 1.0;
        expect(seconds, inInclusiveRange(0.02, limit), reason: 'short effect');

        // The committed file matches the generator, so edits to a recipe
        // cannot be forgotten.
        final notes = recipes[sound];
        expect(notes, isNotNull);
        expect(bytes, generator.encodeWav(generator.render(notes!)));
      });
    }
  });
}
