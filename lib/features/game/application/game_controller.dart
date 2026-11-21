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
import '../domain/game_mode.dart';
import '../domain/game_rules.dart';
import '../domain/game_state.dart';
import '../domain/run_log.dart';

/// Rules for each mode. Overridable so tests can change lives, clocks and
/// pacing.
final gameRulesProvider = Provider.family<GameRules, GameMode>(
  (ref, mode) => GameRules.forMode(mode),
);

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
  bool _recorded = false;

  @override
  GameState build() {
    _rules = ref.watch(gameRulesProvider(mode));
    _startedAt = ref.read(clockProvider)();
    _engine = mode == GameMode.daily
        ? _dailyEngine(_startedAt)
        : (ref.watch(questionEngineProvider)..startSession());
    _recorded = false;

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
    );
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
    final delta = elapsed > _rules.maxTickDelta ? _rules.maxTickDelta : elapsed;

    switch (s.phase) {
      case GamePhase.answering:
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
    final streak = correct ? s.streak + 1 : 0;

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
    if (total != null && outcome != AnswerOutcome.timeout) {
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
      categoryTallies: {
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
      answeredCount: s.answeredCount + 1,
      totalAnswerTime: s.totalAnswerTime + s.questionElapsed,
      lives: correct || !_rules.hasLives ? s.lives : s.lives - 1,
      feedbackRemaining: _rules.feedbackFor(
        correct: correct,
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
      _finish();
      return;
    }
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
      ),
    );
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
