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
    return RunAnswer(
      questionId: id,
      answer: answer as String?,
      elapsed: Duration(microseconds: elapsed),
    );
  }

  /// The question's stable id (bank id, or `math:` / `seq:` + its content).
  final String questionId;

  /// Text of the option picked; null when the time ran out.
  final String? answer;

  /// Time spent on the question before answering (or timing out).
  final Duration elapsed;

  Map<String, Object?> toJson() => {
    'id': questionId,
    'answer': answer,
    'elapsedUs': elapsed.inMicroseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is RunAnswer &&
      other.questionId == questionId &&
      other.answer == answer &&
      other.elapsed == elapsed;

  @override
  int get hashCode => Object.hash(questionId, answer, elapsed);

  @override
  String toString() =>
      'RunAnswer($questionId, ${answer ?? 'timeout'}, '
      '${elapsed.inMilliseconds}ms)';
}
