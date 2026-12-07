import '../../progress/domain/player_progress.dart';
import '../../progress/domain/progression.dart';
import '../../questions/domain/question.dart';
import '../../shop/domain/power_up.dart';
import 'game_mode.dart';
import 'run_log.dart';

enum GamePhase {
  /// Waiting for the player to answer; the clock is running.
  answering,

  /// Showing whether the last answer was right before moving on.
  feedback,

  /// The game would be over, but the player may still use an Extra life
  /// (see [PowerUp.revive]). The clock is stopped.
  lastChance,

  /// The game has ended; [GameState.result] is available.
  over,
}

/// How the last question ended.
enum AnswerOutcome {
  correct,
  wrong,
  timeout,

  /// Skipped with [PowerUp.skip]: no points, no life lost, combo kept.
  skipped,
}

/// Immutable snapshot of a running game.
class GameState {
  const GameState({
    required this.mode,
    required this.phase,
    required this.question,
    required this.questionNumber,
    required this.timeLimit,
    required this.remaining,
    required this.lives,
    required this.maxLives,
    this.totalQuestions,
    this.questionElapsed = Duration.zero,
    this.score = 0,
    this.streak = 0,
    this.bestStreak = 0,
    this.correctCount = 0,
    this.answeredCount = 0,
    this.totalAnswerTime = Duration.zero,
    this.paused = false,
    this.selectedIndex,
    this.lastOutcome,
    this.lastPoints = 0,
    this.lastTimeChange = Duration.zero,
    this.categoryTallies = const {},
    this.answers = const [],
    this.feedbackRemaining = Duration.zero,
    this.result,
    this.gameId = '',
    this.hiddenOptions = const {},
    this.freezeRemaining = Duration.zero,
    this.questionPowerUps = const {},
    this.powerUpsUsed = const {},
    this.revivedAt = const [],
  });

  final GameMode mode;
  final GamePhase phase;
  final Question question;

  /// 1-based number of the current question.
  final int questionNumber;

  /// Null unless the mode has a fixed number of questions.
  final int? totalQuestions;

  /// The clock's full length: per question, or for the whole game in modes
  /// with a shared clock.
  final Duration timeLimit;
  final Duration remaining;

  /// Time spent on the current question so far.
  final Duration questionElapsed;
  final int lives;

  /// Null when the mode has no lives.
  final int? maxLives;
  final int score;

  /// Correct answers in a row right now.
  final int streak;
  final int bestStreak;
  final int correctCount;

  /// Questions resolved so far (answered or timed out).
  final int answeredCount;

  /// Sum of time spent on every resolved question.
  final Duration totalAnswerTime;
  final bool paused;

  /// Option the player picked for the current question (null on timeout or
  /// while still answering).
  final int? selectedIndex;
  final AnswerOutcome? lastOutcome;

  /// Points earned by the last answer.
  final int lastPoints;

  /// Time added (positive) or removed (negative) from a shared clock by the
  /// last answer.
  final Duration lastTimeChange;

  /// Right and total answers per category in this game.
  final Map<QuestionCategory, CategoryTally> categoryTallies;

  /// Every resolved question so far, in order (for score verification).
  final List<RunAnswer> answers;
  final Duration feedbackRemaining;

  /// Set once [phase] is [GamePhase.over].
  final GameResult? result;

  /// Random id of this game; ties its power-up spending to its score.
  final String gameId;

  /// Options hidden by a 50/50 on the current question.
  final Set<int> hiddenOptions;

  /// Time left on a time freeze; the clock stands still until it runs out.
  final Duration freezeRemaining;

  /// Power-ups used on the current question (each at most once).
  final Set<PowerUp> questionPowerUps;

  /// Power-ups used so far in this game.
  final Map<PowerUp, int> powerUpsUsed;

  /// Number of answers given when each Extra life was used.
  final List<int> revivedAt;

  bool get isFrozen => freezeRemaining > Duration.zero;

  int powerUpUses(PowerUp powerUp) => powerUpsUsed[powerUp] ?? 0;

  bool get hasLives => maxLives != null;

  /// Fraction of the time limit still left, 1 → 0.
  double get timeFraction => timeLimit <= Duration.zero
      ? 0
      : (remaining.inMicroseconds / timeLimit.inMicroseconds).clamp(0.0, 1.0);

  GameState copyWith({
    GamePhase? phase,
    Question? question,
    int? questionNumber,
    Duration? timeLimit,
    Duration? remaining,
    Duration? questionElapsed,
    int? lives,
    int? score,
    int? streak,
    int? bestStreak,
    int? correctCount,
    int? answeredCount,
    Duration? totalAnswerTime,
    bool? paused,
    int? Function()? selectedIndex,
    AnswerOutcome? Function()? lastOutcome,
    int? lastPoints,
    Duration? lastTimeChange,
    Map<QuestionCategory, CategoryTally>? categoryTallies,
    List<RunAnswer>? answers,
    Duration? feedbackRemaining,
    GameResult? result,
    Set<int>? hiddenOptions,
    Duration? freezeRemaining,
    Set<PowerUp>? questionPowerUps,
    Map<PowerUp, int>? powerUpsUsed,
    List<int>? revivedAt,
  }) {
    return GameState(
      mode: mode,
      phase: phase ?? this.phase,
      question: question ?? this.question,
      questionNumber: questionNumber ?? this.questionNumber,
      totalQuestions: totalQuestions,
      timeLimit: timeLimit ?? this.timeLimit,
      remaining: remaining ?? this.remaining,
      questionElapsed: questionElapsed ?? this.questionElapsed,
      lives: lives ?? this.lives,
      maxLives: maxLives,
      score: score ?? this.score,
      streak: streak ?? this.streak,
      bestStreak: bestStreak ?? this.bestStreak,
      correctCount: correctCount ?? this.correctCount,
      answeredCount: answeredCount ?? this.answeredCount,
      totalAnswerTime: totalAnswerTime ?? this.totalAnswerTime,
      paused: paused ?? this.paused,
      selectedIndex: selectedIndex != null
          ? selectedIndex()
          : this.selectedIndex,
      lastOutcome: lastOutcome != null ? lastOutcome() : this.lastOutcome,
      lastPoints: lastPoints ?? this.lastPoints,
      lastTimeChange: lastTimeChange ?? this.lastTimeChange,
      categoryTallies: categoryTallies ?? this.categoryTallies,
      answers: answers ?? this.answers,
      feedbackRemaining: feedbackRemaining ?? this.feedbackRemaining,
      result: result ?? this.result,
      gameId: gameId,
      hiddenOptions: hiddenOptions ?? this.hiddenOptions,
      freezeRemaining: freezeRemaining ?? this.freezeRemaining,
      questionPowerUps: questionPowerUps ?? this.questionPowerUps,
      powerUpsUsed: powerUpsUsed ?? this.powerUpsUsed,
      revivedAt: revivedAt ?? this.revivedAt,
    );
  }
}

/// Summary shown on the results screen.
class GameResult {
  const GameResult({
    required this.mode,
    required this.score,
    required this.correctCount,
    required this.answeredCount,
    required this.bestStreak,
    required this.totalAnswerTime,
    required this.previousBest,
    required this.xpGained,
    required this.xpBefore,
    this.dailyStreak,
    this.categoryTallies = const {},
    this.answers = const [],
    this.startedAt,
    this.gameId = '',
    this.revivedAt = const [],
    this.powerUpsUsed = const {},
  });

  final GameMode mode;
  final int score;
  final int correctCount;
  final int answeredCount;
  final int bestStreak;
  final Duration totalAnswerTime;

  /// Best score in [mode] before this game.
  final int previousBest;
  final int xpGained;

  /// Total XP before this game.
  final int xpBefore;

  /// Daily streak after this game (daily challenge only).
  final int? dailyStreak;

  final Map<QuestionCategory, CategoryTally> categoryTallies;

  /// The game's answers, sent with a leaderboard submission.
  final List<RunAnswer> answers;

  /// When the game started (decides which daily challenge it was).
  final DateTime? startedAt;

  /// See [GameState.gameId].
  final String gameId;

  /// See [GameState.revivedAt].
  final List<int> revivedAt;

  /// Power-ups used in the game.
  final Map<PowerUp, int> powerUpsUsed;

  bool get isNewBest => score > previousBest;

  int get bestScore => isNewBest ? score : previousBest;

  int get xpAfter => xpBefore + xpGained;

  int get levelBefore => Progression.levelForXp(xpBefore);

  int get levelAfter => Progression.levelForXp(xpAfter);

  bool get leveledUp => levelAfter > levelBefore;

  /// 0–1; 0 when nothing was answered.
  double get accuracy => answeredCount == 0 ? 0 : correctCount / answeredCount;

  Duration get averageAnswerTime =>
      answeredCount == 0 ? Duration.zero : totalAnswerTime ~/ answeredCount;
}
