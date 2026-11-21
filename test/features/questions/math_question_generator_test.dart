import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/domain/generators/math_question_generator.dart';
import 'package:think_fast/features/questions/domain/question.dart';

/// Independent evaluator for every prompt format the generator produces.
/// Deliberately written separately from the generator so a bug in one is
/// caught by the other.
int evaluatePrompt(String prompt) {
  final percent = RegExp(r'^What is (\d+)% of (\d+)\?$').firstMatch(prompt);
  if (percent != null) {
    final p = int.parse(percent.group(1)!);
    final base = int.parse(percent.group(2)!);
    expect((p * base) % 100, 0, reason: 'Non-integer percentage: $prompt');
    return p * base ~/ 100;
  }

  expect(prompt, endsWith(' = ?'));
  final expression = prompt.substring(0, prompt.length - 4);

  if (expression.endsWith('²')) {
    final n = int.parse(expression.substring(0, expression.length - 1));
    return n * n;
  }

  final tokens = expression.split(' ');
  expect(tokens.length.isOdd, isTrue, reason: 'Malformed: $prompt');

  // Pass 1: × and ÷ (left to right).
  final reduced = <String>[tokens.first];
  for (var i = 1; i < tokens.length; i += 2) {
    final op = tokens[i];
    final right = int.parse(tokens[i + 1]);
    if (op == '×' || op == '÷') {
      final left = int.parse(reduced.removeLast());
      if (op == '÷') {
        expect(left % right, 0, reason: 'Inexact division: $prompt');
      }
      reduced.add('${op == '×' ? left * right : left ~/ right}');
    } else {
      reduced
        ..add(op)
        ..add('$right');
    }
  }

  // Pass 2: + and −.
  var result = int.parse(reduced.first);
  for (var i = 1; i < reduced.length; i += 2) {
    final value = int.parse(reduced[i + 1]);
    result = switch (reduced[i]) {
      '+' => result + value,
      '−' => result - value,
      final op => throw StateError('Unknown operator "$op" in $prompt'),
    };
  }
  return result;
}

void main() {
  const generator = MathQuestionGenerator();

  test('category is math', () {
    expect(generator.category, QuestionCategory.math);
  });

  for (final difficulty in Difficulty.values) {
    test('${difficulty.name}: every answer is correct and options valid', () {
      for (var seed = 0; seed < 2000; seed++) {
        final q = generator.generate(difficulty, Random(seed));

        expect(q.category, QuestionCategory.math);
        expect(q.difficulty, difficulty);
        expect(q.options, hasLength(4));
        expect(q.options.toSet(), hasLength(4), reason: '$q');

        final expected = evaluatePrompt(q.prompt);
        expect(expected, greaterThanOrEqualTo(0), reason: '$q');
        expect(int.parse(q.correctAnswer), expected, reason: '$q');

        for (final option in q.options) {
          expect(int.parse(option), greaterThanOrEqualTo(0), reason: '$q');
        }
        expect(q.id, 'math:${q.prompt}');
      }
    });
  }

  test('difficulty scales the size of the numbers', () {
    double averageAnswer(Difficulty d) {
      var total = 0;
      for (var seed = 0; seed < 500; seed++) {
        total += int.parse(generator.generate(d, Random(seed)).correctAnswer);
      }
      return total / 500;
    }

    final easy = averageAnswer(Difficulty.easy);
    final medium = averageAnswer(Difficulty.medium);
    final hard = averageAnswer(Difficulty.hard);
    expect(easy, lessThan(medium));
    expect(medium, lessThan(hard));
  });

  test('hard includes order-of-operations questions with explanations', () {
    final explained = [
      for (var seed = 0; seed < 300; seed++)
        generator.generate(Difficulty.hard, Random(seed)),
    ].where((q) => q.explanation != null);
    expect(explained, isNotEmpty);
  });

  test('same seed gives the same question', () {
    for (final d in Difficulty.values) {
      final a = generator.generate(d, Random(42));
      final b = generator.generate(d, Random(42));
      expect(a.prompt, b.prompt);
      expect(a.options, b.options);
      expect(a.correctIndex, b.correctIndex);
    }
  });
}
