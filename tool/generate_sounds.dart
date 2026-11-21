// Generates the game's sound effects as small WAV files.
//
// Every sound is synthesised here from sine waves and envelopes, so the
// assets are original, deterministic and free of licensing questions.
// Re-run after changing a sound:
//
//   dart run tool/generate_sounds.dart
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:think_fast/core/audio/game_sound.dart';

const int sampleRate = 22050;

/// One synthesised note.
class Note {
  const Note(
    this.frequency,
    this.start,
    this.length, {
    this.volume = 0.6,
    this.decay = 8,
    this.slideTo,
    this.harmonics = const [1, 0.35, 0.12],
  });

  /// Hz.
  final double frequency;

  /// Seconds from the start of the sound.
  final double start;
  final double length;
  final double volume;

  /// Exponential decay rate; higher is plucky, lower is sustained.
  final double decay;

  /// Optional pitch glide target in Hz.
  final double? slideTo;

  /// Relative amplitudes of the 1st, 2nd, 3rd… harmonics.
  final List<double> harmonics;
}

/// The recipe for each sound.
Map<GameSound, List<Note>> recipes() {
  // Note frequencies (equal temperament).
  const c5 = 523.25, e5 = 659.25, g5 = 783.99;
  const c6 = 1046.5, e6 = 1318.5, g6 = 1568.0, c7 = 2093.0;
  return {
    GameSound.tap: [const Note(1400, 0, 0.04, volume: 0.35, decay: 60)],
    GameSound.correct: [
      const Note(e6, 0, 0.12, decay: 18),
      const Note(g6, 0.07, 0.22, decay: 12),
    ],
    GameSound.wrong: [
      const Note(
        220,
        0,
        0.32,
        volume: 0.5,
        decay: 6,
        slideTo: 140,
        harmonics: [1, 0.6, 0.4, 0.25],
      ),
    ],
    GameSound.tick: [const Note(1000, 0, 0.06, volume: 0.4, decay: 40)],
    GameSound.countdown: [const Note(g5, 0, 0.14, volume: 0.5, decay: 20)],
    GameSound.go: [
      const Note(c6, 0, 0.28, volume: 0.55, decay: 7),
      const Note(g6, 0, 0.28, volume: 0.3, decay: 7),
    ],
    GameSound.combo: [
      const Note(c6, 0, 0.09, volume: 0.45, decay: 25),
      const Note(e6, 0.05, 0.09, volume: 0.45, decay: 25),
      const Note(g6, 0.10, 0.16, volume: 0.45, decay: 16),
    ],
    GameSound.gameOver: [
      const Note(g5, 0, 0.22, volume: 0.5, decay: 6),
      const Note(e5, 0.18, 0.22, volume: 0.5, decay: 6),
      const Note(c5, 0.36, 0.5, volume: 0.5, decay: 4),
    ],
    GameSound.celebrate: [
      const Note(c6, 0, 0.14, volume: 0.45, decay: 14),
      const Note(e6, 0.09, 0.14, volume: 0.45, decay: 14),
      const Note(g6, 0.18, 0.14, volume: 0.45, decay: 14),
      const Note(c7, 0.27, 0.5, volume: 0.45, decay: 5),
    ],
  };
}

Float64List render(List<Note> notes) {
  final end = notes.map((n) => n.start + n.length).reduce(max);
  final samples = Float64List((end * sampleRate).ceil() + 1);
  for (final note in notes) {
    final first = (note.start * sampleRate).round();
    final count = (note.length * sampleRate).round();
    var phase = 0.0;
    for (var i = 0; i < count && first + i < samples.length; i++) {
      final t = i / sampleRate;
      final progress = i / count;
      final slide = note.slideTo;
      final frequency = slide == null
          ? note.frequency
          : note.frequency + (slide - note.frequency) * progress;
      phase += 2 * pi * frequency / sampleRate;
      var wave = 0.0;
      for (var h = 0; h < note.harmonics.length; h++) {
        wave += note.harmonics[h] * sin(phase * (h + 1));
      }
      // 4 ms attack avoids clicks; exponential decay; 8 ms release at the end.
      final attack = min(1.0, t / 0.004);
      final release = min(1.0, (count - i) / (0.008 * sampleRate));
      samples[first + i] +=
          wave * note.volume * attack * release * exp(-note.decay * t);
    }
  }
  return samples;
}

Uint8List encodeWav(Float64List samples) {
  final data = ByteData(44 + samples.length * 2);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      data.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data
    ..setUint32(16, 16, Endian.little) // PCM chunk size
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, 1, Endian.little) // mono
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * 2, Endian.little) // byte rate
    ..setUint16(32, 2, Endian.little) // block align
    ..setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    // Soft clip so overlapping notes never distort harshly.
    final value = (samples[i] / (1 + samples[i].abs() * 0.5)).clamp(-1.0, 1.0);
    data.setInt16(44 + i * 2, (value * 32767).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  final dir = Directory('assets/sounds')..createSync(recursive: true);
  final all = recipes();
  for (final sound in GameSound.values) {
    final notes = all[sound];
    if (notes == null) {
      stderr.writeln('No recipe for ${sound.name}');
      exitCode = 1;
      continue;
    }
    final file = File('${dir.path}/${sound.fileName}');
    file.writeAsBytesSync(encodeWav(render(notes)));
    stdout.writeln('${file.path}  ${file.lengthSync()} bytes');
  }
}
