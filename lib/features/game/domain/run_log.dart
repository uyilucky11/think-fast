import '../../shop/domain/power_up.dart';

/// One resolved question in a game: what was asked, what the player picked
/// and how long they took.
///
/// The leaderboard server replays these to recompute the score itself, so a
/// submitted score is only accepted when the answers really earn it.
class RunAnswer {
  const RunAnswer({
    required this.questionId,
    required this.answer,
    required this.elapsed,
    this.powerUps = const [],
  });

  factory RunAnswer.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final answer = json['answer'];
    final elapsed = json['elapsedUs'];
    if (id is! String || (answer != null && answer is! String)) {
      throw FormatException('Invalid run answer: $json');
    }
    if (elapsed is! int || elapsed < 0) {
      throw FormatException('Invalid run answer time: $json');
    }
    final rawPowerUps = json['powerUps'];
    final powerUps = <PowerUp>[];
    if (rawPowerUps != null) {
      if (rawPowerUps is! List) {
        throw FormatException('Invalid run power-ups: $json');
      }
      for (final raw in rawPowerUps) {
        final p = PowerUp.tryParse(raw as String?);
        if (p == null || !PowerUp.inQuestion.contains(p)) {
          throw FormatException('Invalid run power-up: $json');
        }
        powerUps.add(p);
      }
    }
    return RunAnswer(
      questionId: id,
      answer: answer as String?,
      elapsed: Duration(microseconds: elapsed),
      powerUps: powerUps,
    );
  }

  /// The question's stable id (bank id, or `math:` / `seq:` + its content).
  final String questionId;

  /// Text of the option picked; null when the time ran out or the question
  /// was skipped.
  final String? answer;

  /// Time spent on the question before answering (or timing out).
  final Duration elapsed;

  /// Power-ups used on this question, in the order they were used.
  final List<PowerUp> powerUps;

  bool get skipped => powerUps.contains(PowerUp.skip);

  Map<String, Object?> toJson() => {
    'id': questionId,
    'answer': answer,
    'elapsedUs': elapsed.inMicroseconds,
    if (powerUps.isNotEmpty) 'powerUps': [for (final p in powerUps) p.id],
  };

  @override
  bool operator ==(Object other) =>
      other is RunAnswer &&
      other.questionId == questionId &&
      other.answer == answer &&
      other.elapsed == elapsed &&
      _sameList(other.powerUps, powerUps);

  static bool _sameList(List<PowerUp> a, List<PowerUp> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((same) => same);

  @override
  int get hashCode =>
      Object.hash(questionId, answer, elapsed, Object.hashAll(powerUps));

  @override
  String toString() =>
      'RunAnswer($questionId, ${skipped ? 'skipped' : answer ?? 'timeout'}, '
      '${elapsed.inMilliseconds}ms'
      '${powerUps.isEmpty ? '' : ', ${powerUps.map((p) => p.id).join('+')}'})';
}
