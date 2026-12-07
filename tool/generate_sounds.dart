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
    this.attack = 0.004,
    this.vibrato = 0,
    this.noise = false,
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

  /// Seconds to fade in; longer gives a brassy swell.
  final double attack;

  /// Pitch wobble depth as a fraction of the frequency (6 Hz rate).
  final double vibrato;

  /// A filtered noise burst (a balloon pop) instead of a tone; [frequency]
  /// sets how bright it is.
  final bool noise;
}

/// A balloon pop at [start] seconds.
List<Note> pop(double start, {double brightness = 0.35}) => [
  Note(brightness, start, 0.07, volume: 0.9, decay: 70, noise: true),
  Note(900, start, 0.05, volume: 0.25, decay: 60, slideTo: 300),
];

/// Brass-like tone: rich harmonics, soft swell.
const List<double> _brass = [1, 0.7, 0.5, 0.35, 0.2, 0.12];

/// The recipe for each sound.
Map<GameSound, List<Note>> recipes() {
  // Note frequencies (equal temperament).
  const g5 = 783.99;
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
    // A playful "wah, wah, wah, waaah" on a game without a new best.
    GameSound.gameOver: [
      for (final (i, (f, slide)) in const [
        (311.13, 300.0),
        (293.66, 283.0),
        (277.18, 266.0),
      ].indexed)
        Note(
          f,
          i * 0.26,
          0.24,
          volume: 0.42,
          decay: 2,
          slideTo: slide,
          harmonics: _brass,
          attack: 0.03,
        ),
      const Note(
        261.63,
        0.78,
        0.75,
        volume: 0.42,
        decay: 1.6,
        slideTo: 246,
        harmonics: _brass,
        attack: 0.04,
        vibrato: 0.025,
      ),
    ],
    // A bouncy fanfare, then balloons popping, for a new best or level up.
    GameSound.celebrate: [
      const Note(c6 / 2, 0, 0.11, volume: 0.4, decay: 10, harmonics: _brass),
      const Note(e6 / 2, 0.1, 0.11, volume: 0.4, decay: 10, harmonics: _brass),
      const Note(g6 / 2, 0.2, 0.11, volume: 0.4, decay: 10, harmonics: _brass),
      const Note(
        c6,
        0.3,
        0.55,
        volume: 0.36,
        decay: 3,
        harmonics: _brass,
        vibrato: 0.01,
      ),
      const Note(e6, 0.3, 0.55, volume: 0.2, decay: 3, harmonics: _brass),
      const Note(g6, 0.3, 0.55, volume: 0.16, decay: 3),
      ...pop(0.62),
      ...pop(0.80, brightness: 0.5),
      ...pop(0.93, brightness: 0.28),
      ...pop(1.12, brightness: 0.42),
      const Note(c7, 1.0, 0.3, volume: 0.18, decay: 14),
      const Note(e6 * 2, 1.08, 0.3, volume: 0.14, decay: 14),
    ],
  };
}

Float64List render(List<Note> notes) {
  final end = notes.map((n) => n.start + n.length).reduce(max);
  final samples = Float64List((end * sampleRate).ceil() + 1);
  for (final (index, note) in notes.indexed) {
    final first = (note.start * sampleRate).round();
    // Fixed seed per note keeps the noise (and the files) deterministic.
    final random = Random(index + 1);
    var filtered = 0.0;
    final count = (note.length * sampleRate).round();
    var phase = 0.0;
    for (var i = 0; i < count && first + i < samples.length; i++) {
      final t = i / sampleRate;
      final progress = i / count;
      final slide = note.slideTo;
      var wave = 0.0;
      if (note.noise) {
        // One-pole low-pass filtered noise; frequency (0..1) is brightness.
        filtered += note.frequency * (random.nextDouble() * 2 - 1 - filtered);
        wave = filtered * 2.5;
      } else {
        var frequency = slide == null
            ? note.frequency
            : note.frequency + (slide - note.frequency) * progress;
        frequency *= 1 + note.vibrato * sin(2 * pi * 6 * t);
        phase += 2 * pi * frequency / sampleRate;
        for (var h = 0; h < note.harmonics.length; h++) {
          wave += note.harmonics[h] * sin(phase * (h + 1));
        }
      }
      // Short attack avoids clicks; exponential decay; 8 ms release at the end.
      final attack = min(1.0, t / note.attack);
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
