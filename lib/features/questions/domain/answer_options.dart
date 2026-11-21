import 'dart:math';

/// Answer options in display order plus the index of the correct one.
typedef AnswerOptions = ({List<String> options, int correctIndex});

/// Shuffles [answer] in among [distractors].
///
/// With [keepOrder] the options are shown as given (answer first) — useful
/// for ordered choices such as "True / False".
AnswerOptions buildAnswerOptions({
  required String answer,
  required List<String> distractors,
  required Random random,
  bool keepOrder = false,
}) {
  final options = [answer, ...distractors];
  if (!keepOrder) options.shuffle(random);
  return (options: options, correctIndex: options.indexOf(answer));
}

/// Picks [count] plausible wrong answers for a numeric [answer].
///
/// [preferred] values (typical mistakes, e.g. an off-by-one or using the wrong
/// operator) are used first; any remaining slots are filled with nearby
/// numbers so the options always look believable. Never returns the answer
/// itself, anything in [exclude] (e.g. other defensible answers), duplicates
/// or negative numbers.
List<int> numericDistractors(
  int answer,
  Random random, {
  Iterable<int> preferred = const [],
  Set<int> exclude = const {},
  int count = 3,
}) {
  final result = <int>{};
  bool usable(int value) =>
      value != answer &&
      value >= 0 &&
      !exclude.contains(value) &&
      !result.contains(value);

  final candidates = preferred.toSet().toList()..shuffle(random);
  for (final value in candidates) {
    if (result.length == count) break;
    if (usable(value)) result.add(value);
  }

  // Nearby numbers: spread scales with the size of the answer.
  final spread = max(3, (answer.abs() * 0.15).round());
  var attempts = 0;
  while (result.length < count && attempts < 50) {
    attempts++;
    final offset = random.nextInt(spread) + 1;
    final value = random.nextBool() ? answer + offset : answer - offset;
    if (usable(value)) result.add(value);
  }

  // Guaranteed fallback (only reached for tiny answers like 0 or 1).
  var next = answer + 1;
  while (result.length < count) {
    if (usable(next)) result.add(next);
    next++;
  }

  return result.toList();
}
