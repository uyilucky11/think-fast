import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../leaderboard/application/score_submitter.dart';
import '../../monetization/application/ads_controller.dart';
import '../../monetization/application/purchase_controller.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_sync.dart';
import '../../progress/domain/daily_date.dart';
import '../../progress/domain/progression.dart';
import '../../questions/application/question_engine.dart';
import '../../questions/application/question_providers.dart';
import '../../questions/domain/question.dart';
import '../../questions/domain/question_history.dart';
import '../../shop/application/wallet_controller.dart';
import '../../shop/domain/power_up.dart';
import '../domain/game_mode.dart';
import '../domain/game_rules.dart';
import '../domain/game_state.dart';
import '../domain/run_log.dart';

/// Rules for each mode. Overridable so tests can change lives, clocks and
/// pacing.
final gameRulesProvider = Provider.family<GameRules, GameMode>(
  (ref, mode) => GameRules.forMode(mode),
);

/// Randomness for power-ups (which wrong answers a 50/50 hides).
/// Overridable so tests are reproducible.
final powerUpRandomProvider = Provider<Random>((ref) => Random());

/// Runs one game: serves questions, runs the clock, scores, tracks lives.
///
/// Time only moves forward through [tick], which the game screen drives from
/// a frame ticker. Keeping the clock outside the controller makes every rule
/// deterministic and testable, and the game naturally stops when frames stop.
class GameController extends Notifier<GameState> {
  GameController(this.mode);

  final GameMode mode;

  late GameRules _rules;
  late QuestionEngine _engine;
  late DateTime _startedAt;
  late String _gameId;
  bool _recorded = false;
  late Random _random;

  @override
  GameState build() {
    _rules = ref.watch(gameRulesProvider(mode));
    _startedAt = ref.read(clockProvider)();
    _engine = mode == GameMode.daily
        ? _dailyEngine(_startedAt)
        : (ref.watch(questionEngineProvider)..startSession());
    _recorded = false;
    _random = ref.read(powerUpRandomProvider);
    _gameId = _newGameId();
    // Captured now: providers can't be read while this one is disposed.
    final wallet = ref.read(walletControllerProvider.notifier);
    final gameId = _gameId;
    ref.onDispose(() => wallet.endGame(gameId));

    const questionNumber = 1;
    final question = _nextQuestion(questionNumber: 1, correctCount: 0);
    final timeLimit = _rules.totalTime ?? _limitFor(question, questionNumber);
    return GameState(
      mode: mode,
      phase: GamePhase.answering,
      question: question,
      questionNumber: questionNumber,
      totalQuestions: _rules.questionCount,
      timeLimit: timeLimit,
      remaining: timeLimit,
      lives: _rules.maxLives ?? 0,
      maxLives: _rules.maxLives,
      gameId: _gameId,
    );
  }

  /// 128 random bits, URL-safe.
  static String _newGameId() {
    final random = Random.secure();
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return String.fromCharCodes([
      for (var i = 0; i < 22; i++)
        chars.codeUnitAt(random.nextInt(chars.length)),
    ]);
  }

  /// Everyone gets the same questions on the same day: a fresh engine seeded
  /// by the date, ignoring the player's personal question history.
  QuestionEngine _dailyEngine(DateTime day) => QuestionEngine(
    bank: ref.watch(questionBankProvider),
    history: InMemoryQuestionHistory(),
    random: Random(DailyDate.seed(day)),
  );

  /// Advances the game clock by [elapsed] (time since the previous tick).
  void tick(Duration elapsed) {
    final s = state;
    if (s.paused || s.phase == GamePhase.over || elapsed <= Duration.zero) {
      return;
    }
    var delta = elapsed > _rules.maxTickDelta ? _rules.maxTickDelta : elapsed;

    switch (s.phase) {
      case GamePhase.answering:
        // A time freeze uses up the time first; the clock stands still.
        if (s.isFrozen) {
          final left = s.freezeRemaining - delta;
          if (left > Duration.zero) {
            state = s.copyWith(freezeRemaining: left);
            return;
          }
          state = s.copyWith(freezeRemaining: Duration.zero);
          delta = -left;
          if (delta == Duration.zero) return;
          tick(delta);
          return;
        }
        final remaining = s.remaining - delta;
        final questionElapsed = s.questionElapsed + delta;
        if (remaining <= Duration.zero) {
          state = s.copyWith(questionElapsed: questionElapsed);
          _resolve(AnswerOutcome.timeout, remaining: Duration.zero);
        } else {
          state = s.copyWith(
            remaining: remaining,
            questionElapsed: questionElapsed,
          );
        }
      case GamePhase.feedback:
        final remaining = s.feedbackRemaining - delta;
        if (remaining <= Duration.zero) {
          _advance();
        } else {
          state = s.copyWith(feedbackRemaining: remaining);
        }
      case GamePhase.lastChance:
      case GamePhase.over:
        break;
    }
  }

  /// The player picked option [index]. Ignored unless a question is open.
  void answer(int index) {
    final s = state;
    if (s.paused || s.phase != GamePhase.answering) return;
    if (index < 0 || index >= s.question.options.length) {
      throw RangeError.index(index, s.question.options, 'index');
    }
    if (s.hiddenOptions.contains(index)) return;
    _resolve(
      s.question.isCorrect(index) ? AnswerOutcome.correct : AnswerOutcome.wrong,
      remaining: s.remaining,
      selectedIndex: index,
    );
  }

  /// Ends the feedback pause early and moves to the next question.
  void continueNow() {
    if (!state.paused && state.phase == GamePhase.feedback) _advance();
  }

  /// How many of [powerUp] the player has left.
  int powerUpsLeft(PowerUp powerUp) =>
      ref.read(walletControllerProvider).wallet.count(powerUp);

  /// Whether [powerUp] can be used on the current question right now.
  bool canUse(PowerUp powerUp) {
    final s = state;
    if (s.paused || s.phase != GamePhase.answering) return false;
    if (!PowerUp.inQuestion.contains(powerUp)) return false;
    if (s.questionPowerUps.contains(powerUp)) return false;
    if (powerUp == PowerUp.fiftyFifty && _wrongOptions(s).length < 2) {
      return false;
    }
    return powerUpsLeft(powerUp) > 0;
  }

  List<int> _wrongOptions(GameState s) => [
    for (var i = 0; i < s.question.options.length; i++)
      if (!s.question.isCorrect(i) && !s.hiddenOptions.contains(i)) i,
  ];

  /// Uses a 50/50, time freeze or skip on the current question. Returns
  /// false (and changes nothing) when it can't be used.
  bool usePowerUp(PowerUp powerUp) {
    if (!canUse(powerUp)) return false;
    _take(powerUp);
    final s = state;
    final used = {...s.questionPowerUps, powerUp};
    switch (powerUp) {
      case PowerUp.fiftyFifty:
        final wrong = _wrongOptions(s)..shuffle(_random);
        state = s.copyWith(
          questionPowerUps: used,
          hiddenOptions: {...s.hiddenOptions, ...wrong.take(2)},
        );
      case PowerUp.freeze:
        state = s.copyWith(
          questionPowerUps: used,
          freezeRemaining: GamePowerUps.freezeDuration,
        );
      case PowerUp.skip:
        state = s.copyWith(questionPowerUps: used);
        _resolve(AnswerOutcome.skipped, remaining: s.remaining);
      case PowerUp.revive:
        return false;
    }
    return true;
  }

  /// Takes [powerUp] from the wallet for this game and counts it.
  void _take(PowerUp powerUp) {
    unawaited(
      ref.read(walletControllerProvider.notifier).use(_gameId, powerUp),
    );
    final s = state;
    state = s.copyWith(
      powerUpsUsed: {...s.powerUpsUsed, powerUp: s.powerUpUses(powerUp) + 1},
    );
  }

  /// Whether the game may be saved with an Extra life right now: the player
  /// owns one, or has the coins to buy one.
  bool get canOfferRevive {
    final s = state;
    if (s.revivedAt.length >= GamePowerUps.maxRevives) return false;
    final count = _rules.questionCount;
    // A finished daily (all its questions asked) can't be extended.
    if (count != null && s.questionNumber >= count) return false;
    final wallet = ref.read(walletControllerProvider).wallet;
    return wallet.count(PowerUp.revive) > 0 ||
        wallet.coins >= PowerUp.revive.price;
  }

  /// Uses an Extra life in [GamePhase.lastChance]: one life back (or
  /// [GamePowerUps.reviveTime] on a shared clock) and the game goes on.
  bool revive() {
    final s = state;
    if (s.phase != GamePhase.lastChance) return false;
    if (powerUpsLeft(PowerUp.revive) <= 0) return false;
    _take(PowerUp.revive);
    final total = _rules.totalTime;
    final revived = state;
    state = revived.copyWith(
      lives: _rules.hasLives ? 1 : revived.lives,
      remaining: total == null
          ? revived.remaining
          : (GamePowerUps.reviveTime > total ? total : GamePowerUps.reviveTime),
      revivedAt: [...revived.revivedAt, revived.answers.length],
    );
    _goToNextQuestion();
    return true;
  }

  /// Turns down the Extra life: the game ends.
  void declineRevive() {
    if (state.phase == GamePhase.lastChance) _finish();
  }

  void pause() {
    if (state.phase != GamePhase.over && !state.paused) {
      state = state.copyWith(paused: true);
    }
  }

  void resume() {
    if (state.paused) state = state.copyWith(paused: false);
  }

  /// Ends the game now and records it. Used when the player quits the daily
  /// challenge, whose single attempt must not be restartable.
  void endNow() {
    if (state.phase != GamePhase.over) _finish();
  }

  void _resolve(
    AnswerOutcome outcome, {
    required Duration remaining,
    int? selectedIndex,
  }) {
    final s = state;
    final correct = outcome == AnswerOutcome.correct;
    final skipped = outcome == AnswerOutcome.skipped;
    final streak = skipped ? s.streak : (correct ? s.streak + 1 : 0);

    final window = _rules.speedBonusWindow;
    final points = !correct
        ? 0
        : GameRules.pointsFor(
            difficulty: s.question.difficulty,
            // With a shared clock, speed is judged on this question alone.
            remaining: window != null ? window - s.questionElapsed : remaining,
            timeLimit: window ?? s.timeLimit,
            streak: streak,
          );

    var newRemaining = remaining;
    var timeChange = Duration.zero;
    final total = _rules.totalTime;
    if (total != null &&
        outcome != AnswerOutcome.timeout &&
        outcome != AnswerOutcome.skipped) {
      final change = correct
          ? _rules.correctTimeBonus
          : -_rules.wrongTimePenalty;
      newRemaining = remaining + change;
      if (newRemaining > total) newRemaining = total;
      if (newRemaining < Duration.zero) newRemaining = Duration.zero;
      timeChange = newRemaining - remaining;
    }

    final category = s.question.category;
    final tally = s.categoryTallies[category] ?? (correct: 0, answered: 0);

    state = s.copyWith(
      phase: GamePhase.feedback,
      remaining: newRemaining,
      freezeRemaining: Duration.zero,
      categoryTallies: skipped
          ? s.categoryTallies
          : {
              ...s.categoryTallies,
              category: (
                correct: tally.correct + (correct ? 1 : 0),
                answered: tally.answered + 1,
              ),
            },
      answers: [
        ...s.answers,
        RunAnswer(
          questionId: s.question.id,
          answer: selectedIndex == null
              ? null
              : s.question.options[selectedIndex],
          elapsed: s.questionElapsed,
          powerUps: s.questionPowerUps.toList(),
        ),
      ],
      selectedIndex: () => selectedIndex,
      lastOutcome: () => outcome,
      lastPoints: points,
      lastTimeChange: timeChange,
      score: s.score + points,
      streak: streak,
      bestStreak: streak > s.bestStreak ? streak : s.bestStreak,
      correctCount: s.correctCount + (correct ? 1 : 0),
      answeredCount: s.answeredCount + (skipped ? 0 : 1),
      totalAnswerTime:
          s.totalAnswerTime + (skipped ? Duration.zero : s.questionElapsed),
      lives: correct || skipped || !_rules.hasLives ? s.lives : s.lives - 1,
      feedbackRemaining: _rules.feedbackFor(
        correct: correct || skipped,
        hasExplanation: s.question.explanation != null,
      ),
    );
  }

  bool get _isOver {
    final s = state;
    if (_rules.hasLives && s.lives <= 0) return true;
    if (_rules.hasSharedClock && s.remaining <= Duration.zero) return true;
    final count = _rules.questionCount;
    return count != null && s.questionNumber >= count;
  }

  void _advance() {
    if (_isOver) {
      if (canOfferRevive) {
        state = state.copyWith(
          phase: GamePhase.lastChance,
          feedbackRemaining: Duration.zero,
        );
      } else {
        _finish();
      }
      return;
    }
    _goToNextQuestion();
  }

  /// Moves on to the next question.
  void _goToNextQuestion() {
    final s = state;
    final questionNumber = s.questionNumber + 1;
    final question = _nextQuestion(
      questionNumber: questionNumber,
      correctCount: s.correctCount,
    );
    final timeLimit = _rules.totalTime ?? _limitFor(question, questionNumber);
    state = s.copyWith(
      phase: GamePhase.answering,
      question: question,
      questionNumber: questionNumber,
      timeLimit: timeLimit,
      // A shared clock carries on; otherwise every question starts full.
      remaining: _rules.hasSharedClock ? s.remaining : timeLimit,
      questionElapsed: Duration.zero,
      selectedIndex: () => null,
      lastOutcome: () => null,
      lastPoints: 0,
      lastTimeChange: Duration.zero,
      feedbackRemaining: Duration.zero,
      hiddenOptions: const {},
      freezeRemaining: Duration.zero,
      questionPowerUps: const {},
    );
  }

  Question _nextQuestion({
    required int questionNumber,
    required int correctCount,
  }) => _engine.next(
    difficulty: _rules.difficultyFor(
      questionNumber: questionNumber,
      correctCount: correctCount,
    ),
  );

  Duration _limitFor(Question question, int questionNumber) =>
      _rules.timeLimitFor(question.difficulty, questionNumber: questionNumber);

  void _finish() {
    if (_recorded) return;
    _recorded = true;
    final s = state;
    final xp = Progression.xpForGame(
      mode: mode,
      correctCount: s.correctCount,
      bestStreak: s.bestStreak,
    );
    final recorded = ref
        .read(progressControllerProvider.notifier)
        .recordGame(
          mode: mode,
          score: s.score,
          xp: xp,
          day: _startedAt,
          correct: s.correctCount,
          answered: s.answeredCount,
          bestStreak: s.bestStreak,
          categoryTallies: s.categoryTallies,
        );
    state = s.copyWith(
      phase: GamePhase.over,
      paused: false,
      feedbackRemaining: Duration.zero,
      result: GameResult(
        mode: mode,
        score: s.score,
        correctCount: s.correctCount,
        answeredCount: s.answeredCount,
        bestStreak: s.bestStreak,
        totalAnswerTime: s.totalAnswerTime,
        previousBest: recorded.previousBest,
        xpGained: xp,
        xpBefore: recorded.xpBefore,
        dailyStreak: recorded.dailyStreak,
        categoryTallies: s.categoryTallies,
        answers: s.answers,
        startedAt: _startedAt,
        gameId: _gameId,
        revivedAt: s.revivedAt,
        powerUpsUsed: s.powerUpsUsed,
      ),
    );
    ref.read(walletControllerProvider.notifier).endGame(_gameId);
    if (ref.read(monetizationEnabledProvider)) {
      ref.read(adsControllerProvider.notifier).gameFinished();
    }
    // Online extras; both are no-ops offline and never block the game.
    unawaited(ref.read(progressSyncProvider.notifier).sync());
    unawaited(
      ref.read(scoreSubmitterProvider.notifier).submitGame(state.result!),
    );
  }
}

/// One game per visit to the game screen; disposed when the player leaves.
final gameControllerProvider = NotifierProvider.autoDispose
    .family<GameController, GameState, GameMode>(GameController.new);
