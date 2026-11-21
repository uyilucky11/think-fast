import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/domain/generators/sequence_question_generator.dart';
import 'package:think_fast/features/questions/domain/question.dart';

List<int> _diffs(List<int> t) => [
  for (var i = 1; i < t.length; i++) t[i] - t[i - 1],
];

bool _allEqual(List<int> values) => values.toSet().length == 1;

bool _isPrime(int n) {
  if (n < 2) return false;
  for (var i = 2; i * i <= n; i++) {
    if (n % i == 0) return false;
  }
  return true;
}

int _nextPrime(int n) {
  var candidate = n + 1;
  while (!_isPrime(candidate)) {
    candidate++;
  }
  return candidate;
}

/// Independent solvers: each returns the next term if the visible terms fit
/// its pattern, otherwise null.
final List<int? Function(List<int>)> _solvers = [
  // Constant step.
  (t) {
    final d = _diffs(t);
    return _allEqual(d) ? t.last + d.last : null;
  },
  // Constant integer ratio.
  (t) {
    if (t.first == 0) return null;
    for (var i = 1; i < t.length; i++) {
      if (t[i] % t[i - 1] != 0) return null;
    }
    final ratios = [for (var i = 1; i < t.length; i++) t[i] ~/ t[i - 1]];
    return _allEqual(ratios) ? t.last * ratios.last : null;
  },
  // Each term is the sum of the previous two.
  (t) {
    for (var i = 2; i < t.length; i++) {
      if (t[i] != t[i - 1] + t[i - 2]) return null;
    }
    return t.last + t[t.length - 2];
  },
  // Constant second difference (squares, growing steps).
  (t) {
    final d1 = _diffs(t);
    final d2 = _diffs(d1);
    return _allEqual(d2) ? t.last + d1.last + d2.last : null;
  },
  // Constant third difference (cubes).
  (t) {
    final d1 = _diffs(t);
    final d2 = _diffs(d1);
    final d3 = _diffs(d2);
    return _allEqual(d3) ? t.last + d1.last + d2.last + d3.last : null;
  },
  // Two alternating steps.
  (t) {
    final d = _diffs(t);
    for (var i = 2; i < d.length; i++) {
      if (d[i] != d[i - 2]) return null;
    }
    return t.last + d[d.length - 2];
  },
  // Double the previous term and add a constant.
  (t) {
    final c = [for (var i = 1; i < t.length; i++) t[i] - 2 * t[i - 1]];
    return _allEqual(c) ? 2 * t.last + c.last : null;
  },
  // Consecutive primes.
  (t) {
    if (!t.every(_isPrime)) return null;
    for (var i = 1; i < t.length; i++) {
      if (_nextPrime(t[i - 1]) != t[i]) return null;
    }
    return _nextPrime(t.last);
  },
];

List<int> _visibleTerms(Question q) {
  final line = q.prompt.split('\n').last;
  expect(line, endsWith(', ?'));
  return line.substring(0, line.length - 3).split(', ').map(int.parse).toList();
}

void main() {
  const generator = SequenceQuestionGenerator();

  test('category is logic', () {
    expect(generator.category, QuestionCategory.logic);
  });

  for (final difficulty in Difficulty.values) {
    test('${difficulty.name}: answer matches an independent solver', () {
      for (var seed = 0; seed < 2000; seed++) {
        final q = generator.generate(difficulty, Random(seed));
        final terms = _visibleTerms(q);
        final answer = int.parse(q.correctAnswer);

        expect(terms, hasLength(SequenceQuestionGenerator.visibleTerms));
        expect(terms.every((t) => t > 0), isTrue, reason: '$q');
        expect(q.options, hasLength(4));
        expect(q.options.toSet(), hasLength(4), reason: '$q');
        expect(q.difficulty, difficulty);

        final predictions = {for (final solve in _solvers) solve(terms)}
          ..remove(null);
        expect(
          predictions,
          contains(answer),
          reason: 'No solver explains $terms -> $answer',
        );

        // Fairness: an alternative valid pattern must not be offered as a
        // "wrong" option.
        final wrongOptions = q.options
            .where((o) => o != q.correctAnswer)
            .map(int.parse)
            .toSet();
        expect(
          predictions.intersection(wrongOptions),
          isEmpty,
          reason:
              'Ambiguous: $terms has valid answers $predictions, '
              'options ${q.options}',
        );
      }
    });
  }

  test('same seed gives the same question', () {
    final a = generator.generate(Difficulty.hard, Random(9));
    final b = generator.generate(Difficulty.hard, Random(9));
    expect(a.prompt, b.prompt);
    expect(a.options, b.options);
  });
}
