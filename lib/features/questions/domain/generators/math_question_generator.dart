import 'dart:math';

import '../answer_options.dart';
import '../question.dart';
import '../question_generator.dart';

/// Typographic operators used in prompts.
abstract final class MathSymbols {
  static const String plus = '+';
  static const String minus = '−'; // U+2212, nicer than a hyphen
  static const String times = '×';
  static const String divide = '÷';
}

/// Generates mental-arithmetic questions whose size and complexity scale with
/// [Difficulty]. Answers are always non-negative integers.
class MathQuestionGenerator implements QuestionGenerator {
  const MathQuestionGenerator();

  @override
  QuestionCategory get category => QuestionCategory.math;

  @override
  Question generate(Difficulty difficulty, Random random) {
    final builders = switch (difficulty) {
      Difficulty.easy => const [_addSmall, _subtractSmall, _multiplySmall],
      Difficulty.medium => const [
        _addLarge,
        _subtractLarge,
        _timesTable,
        _divide,
      ],
      Difficulty.hard => const [
        _multiplyTwoDigit,
        _precedenceAdd,
        _multiplySubtract,
        _square,
        _percentage,
      ],
    };
    final problem = builders[random.nextInt(builders.length)](random);

    final distractors = numericDistractors(
      problem.answer,
      random,
      preferred: problem.nearMisses,
    );
    final options = buildAnswerOptions(
      answer: '${problem.answer}',
      distractors: [for (final d in distractors) '$d'],
      random: random,
    );

    return Question(
      id: 'math:${problem.prompt}',
      category: category,
      difficulty: difficulty,
      prompt: problem.prompt,
      options: options.options,
      correctIndex: options.correctIndex,
      explanation: problem.explanation,
    );
  }
}

class _Problem {
  const _Problem(this.prompt, this.answer, this.nearMisses, [this.explanation]);

  final String prompt;
  final int answer;

  /// Typical wrong answers a rushed player might pick.
  final List<int> nearMisses;
  final String? explanation;
}

/// Inclusive random integer in [min, max].
int _between(Random random, int min, int max) =>
    min + random.nextInt(max - min + 1);

String _equation(String expression) => '$expression = ?';

/// Swaps the last two digits (e.g. 47 -> 74), a classic rushed-reading error.
int _swapLastDigits(int value) {
  final text = '$value';
  if (text.length < 2) return value;
  final chars = text.split('');
  final last = chars.length - 1;
  final tmp = chars[last];
  chars[last] = chars[last - 1];
  chars[last - 1] = tmp;
  return int.parse(chars.join());
}

// ---------------------------------------------------------------- easy

_Problem _addSmall(Random r) {
  final a = _between(r, 1, 20);
  final b = _between(r, 1, 20);
  final sum = a + b;
  return _Problem(_equation('$a ${MathSymbols.plus} $b'), sum, [
    sum + 1,
    sum - 1,
    sum + 10,
    (a - b).abs(),
  ]);
}

_Problem _subtractSmall(Random r) {
  final a = _between(r, 5, 20);
  final b = _between(r, 1, a);
  final diff = a - b;
  return _Problem(_equation('$a ${MathSymbols.minus} $b'), diff, [
    diff + 1,
    diff - 1,
    a + b,
  ]);
}

_Problem _multiplySmall(Random r) {
  final a = _between(r, 2, 5);
  final b = _between(r, 1, 10);
  final product = a * b;
  return _Problem(_equation('$a ${MathSymbols.times} $b'), product, [
    a * (b + 1),
    a * (b - 1),
    a + b,
  ]);
}

// ---------------------------------------------------------------- medium

_Problem _addLarge(Random r) {
  final a = _between(r, 15, 99);
  final b = _between(r, 15, 99);
  final sum = a + b;
  return _Problem(_equation('$a ${MathSymbols.plus} $b'), sum, [
    sum + 10,
    sum - 10,
    sum + 1,
    _swapLastDigits(sum),
  ]);
}

_Problem _subtractLarge(Random r) {
  final a = _between(r, 30, 99);
  final b = _between(r, 11, a - 5);
  final diff = a - b;
  return _Problem(_equation('$a ${MathSymbols.minus} $b'), diff, [
    diff + 10,
    diff - 10,
    diff + 2,
    _swapLastDigits(diff),
  ]);
}

_Problem _timesTable(Random r) {
  final a = _between(r, 3, 12);
  final b = _between(r, 3, 12);
  final product = a * b;
  return _Problem(_equation('$a ${MathSymbols.times} $b'), product, [
    a * (b + 1),
    (a - 1) * b,
    product + 2,
    _swapLastDigits(product),
  ]);
}

_Problem _divide(Random r) {
  final divisor = _between(r, 2, 12);
  final quotient = _between(r, 2, 12);
  final dividend = divisor * quotient;
  return _Problem(
    _equation('$dividend ${MathSymbols.divide} $divisor'),
    quotient,
    [quotient + 1, quotient - 1, quotient + 2, divisor],
  );
}

// ---------------------------------------------------------------- hard

_Problem _multiplyTwoDigit(Random r) {
  final a = _between(r, 13, 99);
  final b = _between(r, 3, 9);
  final product = a * b;
  return _Problem(_equation('$a ${MathSymbols.times} $b'), product, [
    product + b,
    product - b,
    product + 10,
    _swapLastDigits(product),
  ]);
}

_Problem _precedenceAdd(Random r) {
  final a = _between(r, 2, 20);
  final b = _between(r, 2, 9);
  final c = _between(r, 2, 9);
  final answer = a + b * c;
  final leftToRight = (a + b) * c;
  return _Problem(
    _equation('$a ${MathSymbols.plus} $b ${MathSymbols.times} $c'),
    answer,
    [leftToRight, answer + 1, answer - c],
    'Multiplication comes before addition: '
    '$b ${MathSymbols.times} $c = ${b * c}, then $a ${MathSymbols.plus} '
    '${b * c} = $answer.',
  );
}

_Problem _multiplySubtract(Random r) {
  final a = _between(r, 3, 12);
  final b = _between(r, 3, 12);
  final c = _between(r, 1, min(a * b - 1, 30));
  final answer = a * b - c;
  return _Problem(
    _equation('$a ${MathSymbols.times} $b ${MathSymbols.minus} $c'),
    answer,
    [if (b > c) a * (b - c), answer + 1, answer - 1, answer + 2 * c],
    'Multiply first: $a ${MathSymbols.times} $b = ${a * b}, then '
    '${a * b} ${MathSymbols.minus} $c = $answer.',
  );
}

_Problem _square(Random r) {
  final n = _between(r, 11, 20);
  final answer = n * n;
  return _Problem(_equation('$n²'), answer, [
    n * (n - 1),
    n * (n + 1),
    n * 2,
    answer + 10,
  ]);
}

_Problem _percentage(Random r) {
  const percents = [10, 20, 25, 50, 75];
  final percent = percents[r.nextInt(percents.length)];
  // Multiples of 20 give whole-number answers for every percent above.
  final base = 20 * _between(r, 2, 25);
  final answer = base * percent ~/ 100;
  return _Problem('What is $percent% of $base?', answer, [
    answer + base ~/ 10,
    answer - base ~/ 10,
    base - answer,
    answer * 2,
  ]);
}
