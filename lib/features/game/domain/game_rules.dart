import '../../questions/domain/question.dart';
import 'game_mode.dart';

/// What decides when questions get harder.
enum DifficultyRamp {
  /// The n-th question asked (Classic, Survival, Daily).
  questionNumber,

  /// Correct answers so far (Time Attack, where questions fly by).
  correctAnswers,
}

/// Tunable rules for a game: lives, clocks, difficulty ramp, scoring and
/// pacing.
///
/// Pure Dart and immutable so every rule can be unit-tested. Each
/// [GameMode] gets its rules from [GameRules.forMode].
class GameRules {
  const GameRules({
    this.maxLives = 3,
    this.easyTimeLimit = const Duration(seconds: 10),
    this.mediumTimeLimit = const Duration(seconds: 12),
    this.hardTimeLimit = const Duration(seconds: 15),
    this.ramp = DifficultyRamp.questionNumber,
    this.mediumFrom = 6,
    this.hardFrom = 16,
    this.timeLimitShrink = Duration.zero,
    this.minTimeLimit = const Duration(seconds: 4),
    this.totalTime,
    this.correctTimeBonus = Duration.zero,
    this.wrongTimePenalty = Duration.zero,
    this.speedBonusWindow,
    this.questionCount,
    this.correctFeedback = const Duration(milliseconds: 800),
    this.wrongFeedback = const Duration(milliseconds: 1800),
    this.explanationFeedback = const Duration(milliseconds: 3500),
    this.maxTickDelta = const Duration(milliseconds: 100),
  }) : assert(maxLives == null || maxLives > 0, 'maxLives must be positive'),
       assert(
         0 < mediumFrom && mediumFrom <= hardFrom,
         'Difficulty thresholds must be ascending',
       ),
       assert(
         maxLives != null || totalTime != null || questionCount != null,
         'A game needs at least one way to end',
       );

  /// 3 lives, gentle ramp.
  static const GameRules classic = GameRules();

  /// One shared 60 s clock instead of lives; difficulty follows correct
  /// answers. The clock is frozen while feedback shows, so feedback is short.
  static const GameRules timeAttack = GameRules(
    maxLives: null,
    totalTime: Duration(seconds: 60),
    correctTimeBonus: Duration(seconds: 1),
    wrongTimePenalty: Duration(seconds: 3),
    speedBonusWindow: Duration(seconds: 6),
    ramp: DifficultyRamp.correctAnswers,
    mediumFrom: 5,
    hardFrom: 12,
    correctFeedback: Duration(milliseconds: 350),
    wrongFeedback: Duration(milliseconds: 900),
    explanationFeedback: Duration(milliseconds: 1800),
  );

  /// One life; difficulty climbs fast and every question has less time.
  static const GameRules survival = GameRules(
    maxLives: 1,
    mediumFrom: 4,
    hardFrom: 10,
    timeLimitShrink: Duration(milliseconds: 250),
    minTimeLimit: Duration(seconds: 5),
  );

  /// A fixed 15-question run (5 easy, 5 medium, 5 hard) with 3 lives.
  static const GameRules daily = GameRules(
    questionCount: 15,
    mediumFrom: 6,
    hardFrom: 11,
  );

  static GameRules forMode(GameMode mode) => switch (mode) {
    GameMode.classic => classic,
    GameMode.timeAttack => timeAttack,
    GameMode.survival => survival,
    GameMode.daily => daily,
  };

  /// Null means the mode has no lives (see [totalTime]).
  final int? maxLives;
  final Duration easyTimeLimit;
  final Duration mediumTimeLimit;
  final Duration hardTimeLimit;
  final DifficultyRamp ramp;

  /// Ramp value (question number or correct answers, see [ramp]) at which
  /// medium questions start. Question numbers are 1-based.
  final int mediumFrom;

  /// Ramp value at which hard questions start.
  final int hardFrom;

  /// Taken off each question's time limit per question already asked.
  final Duration timeLimitShrink;

  /// Floor for [timeLimitShrink].
  final Duration minTimeLimit;

  /// One clock shared by the whole game instead of a clock per question.
  final Duration? totalTime;

  /// Added to [totalTime]'s clock for a correct answer (capped at
  /// [totalTime]).
  final Duration correctTimeBonus;

  /// Taken off [totalTime]'s clock for a wrong answer.
  final Duration wrongTimePenalty;

  /// With a shared clock there is no per-question limit, so the speed bonus
  /// is measured against this window instead.
  final Duration? speedBonusWindow;

  /// The game ends after this many questions.
  final int? questionCount;

  /// How long the result of a correct answer is shown.
  final Duration correctFeedback;

  /// How long a wrong answer / timeout is shown (so the player can see the
  /// right answer).
  final Duration wrongFeedback;

  /// Used instead of [wrongFeedback] when the question has an explanation.
  final Duration explanationFeedback;

  /// Longest time a single tick may consume. A frame stall (or the app being
  /// suspended) must never silently eat the player's time.
  final Duration maxTickDelta;

  bool get hasLives => maxLives != null;

  bool get hasSharedClock => totalTime != null;

  /// Difficulty of the [questionNumber]-th question (1-based) after
  /// [correctCount] correct answers.
  Difficulty difficultyFor({
    required int questionNumber,
    required int correctCount,
  }) {
    final value = switch (ramp) {
      DifficultyRamp.questionNumber => questionNumber,
      // +1 so that thresholds read the same way: "from the 5th".
      DifficultyRamp.correctAnswers => correctCount + 1,
    };
    if (value >= hardFrom) return Difficulty.hard;
    if (value >= mediumFrom) return Difficulty.medium;
    return Difficulty.easy;
  }

  /// Time allowed for the [questionNumber]-th question (ignored when the
  /// mode has a shared clock).
  Duration timeLimitFor(Difficulty difficulty, {int questionNumber = 1}) {
    final base = switch (difficulty) {
      Difficulty.easy => easyTimeLimit,
      Difficulty.medium => mediumTimeLimit,
      Difficulty.hard => hardTimeLimit,
    };
    if (timeLimitShrink == Duration.zero) return base;
    final shrunk = base - timeLimitShrink * (questionNumber - 1);
    return shrunk < minTimeLimit ? minTimeLimit : shrunk;
  }

  /// Points for a correct answer before speed bonus and combo.
  static int basePoints(Difficulty difficulty) => switch (difficulty) {
    Difficulty.easy => 100,
    Difficulty.medium => 200,
    Difficulty.hard => 300,
  };

  /// Score multiplier for a streak of [streak] correct answers in a row
  /// (including the one just answered).
  static double comboMultiplier(int streak) {
    if (streak >= 10) return 3;
    if (streak >= 6) return 2;
    if (streak >= 3) return 1.5;
    return 1;
  }

  /// Points for a correct answer.
  ///
  /// A speed bonus of up to the base value is awarded in proportion to the
  /// time left, then the combo multiplier for [streak] is applied.
  static int pointsFor({
    required Difficulty difficulty,
    required Duration remaining,
    required Duration timeLimit,
    required int streak,
  }) {
    final base = basePoints(difficulty);
    final fraction = timeLimit <= Duration.zero
        ? 0.0
        : (remaining.inMicroseconds / timeLimit.inMicroseconds).clamp(0.0, 1.0);
    final speedBonus = (base * fraction).round();
    return ((base + speedBonus) * comboMultiplier(streak)).round();
  }

  Duration feedbackFor({required bool correct, required bool hasExplanation}) {
    if (correct) return correctFeedback;
    return hasExplanation ? explanationFeedback : wrongFeedback;
  }
}
