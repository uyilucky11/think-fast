import 'dart:math';

import '../answer_options.dart';
import '../question.dart';
import '../question_generator.dart';

/// Generates "what comes next?" number-sequence puzzles (logic category).
class SequenceQuestionGenerator implements QuestionGenerator {
  const SequenceQuestionGenerator();

  /// How many terms of the sequence are shown before the "?".
  static const int visibleTerms = 5;

  @override
  QuestionCategory get category => QuestionCategory.logic;

  @override
  Question generate(Difficulty difficulty, Random random) {
    final builders = switch (difficulty) {
      Difficulty.easy => const [_countUp, _countDown, _doubling],
      Difficulty.medium => const [
        _bigSteps,
        _tripling,
        _squares,
        _alternatingSteps,
      ],
      Difficulty.hard => const [
        _fibonacciLike,
        _growingSteps,
        _cubes,
        _doubleAndAdd,
        _primes,
      ],
    };
    final terms = builders[random.nextInt(builders.length)](random);
    assert(terms.length == visibleTerms + 1);

    final shown = terms.sublist(0, visibleTerms);
    final answer = terms.last;
    final last = shown.last;
    final lastStep = last - shown[shown.length - 2];

    final distractors = numericDistractors(
      answer,
      random,
      preferred: [
        last + lastStep, // assumes the step never changes
        answer + 1,
        answer - 1,
        answer + lastStep,
      ],
      // A short sequence can fit more than one rule. Never offer another
      // rule's answer as "wrong" — the player would be right to pick it.
      exclude: alternativeAnswers(shown),
    );
    final options = buildAnswerOptions(
      answer: '$answer',
      distractors: [for (final d in distractors) '$d'],
      random: random,
    );

    final sequence = shown.join(', ');
    return Question(
      id: 'seq:$sequence',
      category: category,
      difficulty: difficulty,
      prompt: 'What comes next?\n$sequence, ?',
      options: options.options,
      correctIndex: options.correctIndex,
    );
  }

  /// Every "next term" that some common rule would justify for [terms].
  static Set<int> alternativeAnswers(List<int> terms) => {
    for (final rule in _rules)
      if (rule(terms) case final int next) next,
  };
}

const int _length = SequenceQuestionGenerator.visibleTerms + 1;

// ------------------------------------------------------- rule detectors
//
// Each returns the next term if [t] fits the rule, otherwise null.

List<int> _diffs(List<int> t) => [
  for (var i = 1; i < t.length; i++) t[i] - t[i - 1],
];

bool _allEqual(List<int> values) => values.toSet().length <= 1;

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

const List<int? Function(List<int>)> _rules = [
  _constantStep,
  _constantRatio,
  _sumOfPreviousTwo,
  _constantSecondDifference,
  _constantThirdDifference,
  _alternatingDifference,
  _doublePlusConstant,
  _consecutivePrimes,
];

int? _constantStep(List<int> t) {
  final d = _diffs(t);
  return _allEqual(d) ? t.last + d.last : null;
}

int? _constantRatio(List<int> t) {
  if (t.contains(0)) return null;
  for (var i = 1; i < t.length; i++) {
    if (t[i] % t[i - 1] != 0) return null;
  }
  final ratios = [for (var i = 1; i < t.length; i++) t[i] ~/ t[i - 1]];
  return _allEqual(ratios) ? t.last * ratios.last : null;
}

int? _sumOfPreviousTwo(List<int> t) {
  for (var i = 2; i < t.length; i++) {
    if (t[i] != t[i - 1] + t[i - 2]) return null;
  }
  return t.last + t[t.length - 2];
}

int? _constantSecondDifference(List<int> t) {
  final d1 = _diffs(t);
  final d2 = _diffs(d1);
  return _allEqual(d2) ? t.last + d1.last + d2.last : null;
}

int? _constantThirdDifference(List<int> t) {
  final d1 = _diffs(t);
  final d2 = _diffs(d1);
  final d3 = _diffs(d2);
  return _allEqual(d3) ? t.last + d1.last + d2.last + d3.last : null;
}

int? _alternatingDifference(List<int> t) {
  final d = _diffs(t);
  for (var i = 2; i < d.length; i++) {
    if (d[i] != d[i - 2]) return null;
  }
  return t.last + d[d.length - 2];
}

int? _doublePlusConstant(List<int> t) {
  final c = [for (var i = 1; i < t.length; i++) t[i] - 2 * t[i - 1]];
  return _allEqual(c) ? 2 * t.last + c.last : null;
}

int? _consecutivePrimes(List<int> t) {
  if (!t.every(_isPrime)) return null;
  for (var i = 1; i < t.length; i++) {
    if (_nextPrime(t[i - 1]) != t[i]) return null;
  }
  return _nextPrime(t.last);
}

int _between(Random random, int min, int max) =>
    min + random.nextInt(max - min + 1);

List<int> _arithmetic(int start, int step) => [
  for (var i = 0; i < _length; i++) start + step * i,
];

List<int> _geometric(int start, int ratio) {
  final terms = [start];
  while (terms.length < _length) {
    terms.add(terms.last * ratio);
  }
  return terms;
}

// ---------------------------------------------------------------- easy

List<int> _countUp(Random r) =>
    _arithmetic(_between(r, 1, 20), _between(r, 2, 5));

List<int> _countDown(Random r) {
  final step = _between(r, 2, 5);
  // Start high enough that every term stays positive.
  final start = step * _length + _between(r, 1, 20);
  return _arithmetic(start, -step);
}

List<int> _doubling(Random r) => _geometric(_between(r, 1, 5), 2);

// ---------------------------------------------------------------- medium

List<int> _bigSteps(Random r) =>
    _arithmetic(_between(r, 1, 30), _between(r, 6, 15));

List<int> _tripling(Random r) => _geometric(_between(r, 1, 3), 3);

List<int> _squares(Random r) {
  final start = _between(r, 1, 6);
  return [for (var n = start; n < start + _length; n++) n * n];
}

/// Two steps that alternate, e.g. +2, +5, +2, +5 ...
List<int> _alternatingSteps(Random r) {
  final a = _between(r, 1, 6);
  var b = _between(r, 1, 9);
  if (b == a) b += 3;
  final terms = [_between(r, 1, 15)];
  while (terms.length < _length) {
    terms.add(terms.last + (terms.length.isOdd ? a : b));
  }
  return terms;
}

// ---------------------------------------------------------------- hard

List<int> _fibonacciLike(Random r) {
  final terms = [_between(r, 1, 5), _between(r, 1, 6)];
  while (terms.length < _length) {
    terms.add(terms[terms.length - 1] + terms[terms.length - 2]);
  }
  return terms;
}

/// The step itself grows each time, e.g. +2, +3, +4, +5 ...
List<int> _growingSteps(Random r) {
  var step = _between(r, 1, 4);
  final increment = _between(r, 1, 3);
  final terms = [_between(r, 1, 20)];
  while (terms.length < _length) {
    terms.add(terms.last + step);
    step += increment;
  }
  return terms;
}

List<int> _cubes(Random r) {
  final start = _between(r, 1, 3);
  return [for (var n = start; n < start + _length; n++) n * n * n];
}

/// Each term is the previous one doubled plus a constant, e.g. 1, 3, 7, 15.
List<int> _doubleAndAdd(Random r) {
  final add = _between(r, 1, 3);
  final terms = [_between(r, 1, 4)];
  while (terms.length < _length) {
    terms.add(terms.last * 2 + add);
  }
  return terms;
}

const List<int> _firstPrimes = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41];

List<int> _primes(Random r) {
  final start = r.nextInt(_firstPrimes.length - _length + 1);
  return _firstPrimes.sublist(start, start + _length);
}
