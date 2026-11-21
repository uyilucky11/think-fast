import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/domain/answer_options.dart';

void main() {
  group('numericDistractors', () {
    test('never returns the answer, duplicates or negatives', () {
      for (var seed = 0; seed < 500; seed++) {
        final random = Random(seed);
        final answer = random.nextInt(500);
        final result = numericDistractors(
          answer,
          random,
          preferred: [answer, answer - 1, answer + 1, -5, answer + 1],
        );
        expect(result, hasLength(3));
        expect(result.toSet(), hasLength(3));
        expect(result, isNot(contains(answer)));
        expect(result.every((v) => v >= 0), isTrue, reason: '$result');
      }
    });

    test('handles tiny answers like 0 and 1', () {
      for (final answer in [0, 1, 2]) {
        final result = numericDistractors(answer, Random(1));
        expect(result, hasLength(3));
        expect(result, isNot(contains(answer)));
        expect(result.every((v) => v >= 0), isTrue);
      }
    });

    test('never returns excluded values, even when preferred', () {
      for (var seed = 0; seed < 200; seed++) {
        final result = numericDistractors(
          10,
          Random(seed),
          preferred: [9, 11, 12],
          exclude: {9, 11, 8, 13},
        );
        expect(result.toSet().intersection({9, 11, 8, 13}), isEmpty);
        expect(result, hasLength(3));
      }
    });

    test('uses preferred near-misses first', () {
      final result = numericDistractors(50, Random(3), preferred: [49, 51, 60]);
      expect(result.toSet(), {49, 51, 60});
    });
  });

  group('buildAnswerOptions', () {
    test('keeps the correct index pointing at the answer', () {
      for (var seed = 0; seed < 100; seed++) {
        final result = buildAnswerOptions(
          answer: 'A',
          distractors: ['B', 'C', 'D'],
          random: Random(seed),
        );
        expect(result.options[result.correctIndex], 'A');
        expect(result.options.toSet(), {'A', 'B', 'C', 'D'});
      }
    });

    test('shuffles the answer position across seeds', () {
      final positions = {
        for (var seed = 0; seed < 100; seed++)
          buildAnswerOptions(
            answer: 'A',
            distractors: ['B', 'C', 'D'],
            random: Random(seed),
          ).correctIndex,
      };
      expect(positions, {0, 1, 2, 3});
    });

    test('keepOrder leaves options as authored', () {
      final result = buildAnswerOptions(
        answer: 'True',
        distractors: ['False'],
        random: Random(7),
        keepOrder: true,
      );
      expect(result.options, ['True', 'False']);
      expect(result.correctIndex, 0);
    });
  });
}
