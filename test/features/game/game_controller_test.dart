import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/game/application/game_controller.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_rules.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';
import 'package:think_fast/features/progress/domain/progression.dart';
import 'package:think_fast/features/questions/application/question_providers.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';
import 'package:think_fast/features/shop/application/wallet_controller.dart';
import 'package:think_fast/features/shop/data/wallet_repository.dart';
import 'package:think_fast/features/shop/domain/power_up.dart';
import 'package:think_fast/features/shop/domain/wallet.dart';

import '../../helpers/test_questions.dart';
import '../../helpers/test_storage.dart';

/// A running game in its own container.
class _Game {
  _Game(this.container, this.mode);

  final ProviderContainer container;
  final GameMode mode;

  GameState get s => container.read(gameControllerProvider(mode));

  GameController get c => container.read(gameControllerProvider(mode).notifier);

  int get wrongIndex => s.question.correctIndex == 0 ? 1 : 0;

  void answerRight() => c.answer(s.question.correctIndex);

  void answerWrong() => c.answer(wrongIndex);

  /// Ticks in 50 ms steps (under the clamp) for [total].
  void advance(Duration total) {
    const step = Duration(milliseconds: 50);
    var left = total;
    while (left > Duration.zero) {
      final d = left < step ? left : step;
      c.tick(d);
      left -= d;
    }
  }
}

void main() {
  late Directory dir;
  late Box<dynamic> statsBox;
  late QuestionBank bank;
  final today = DateTime(2026, 11, 20, 10);
  final classicLives = GameRules.classic.maxLives!;

  setUpAll(() => bank = loadTestBank());

  setUp(() async {
    dir = await initTestHive();
    statsBox = await openMemoryBox();
  });
  tearDown(() => disposeTestHive(dir));

  _Game start({
    GameMode mode = GameMode.classic,
    GameRules? rules,
    DateTime? now,
    Wallet? wallet,
  }) {
    if (wallet != null) {
      // The device's copy (what the game reads) and the offline "server".
      statsBox
        ..put(WalletCache.walletKey, jsonEncode(wallet.toJson()))
        ..put(LocalWalletRepository.walletKey, jsonEncode(wallet.toJson()));
    }
    final container = ProviderContainer(
      overrides: [
        statsBoxProvider.overrideWithValue(statsBox),
        settingsBoxProvider.overrideWithValue(statsBox),
        questionBankProvider.overrideWithValue(bank),
        questionEngineProvider.overrideWithValue(testEngine(bank)),
        clockProvider.overrideWithValue(() => now ?? today),
        if (rules != null) gameRulesProvider(mode).overrideWithValue(rules),
      ],
    );
    addTearDown(container.dispose);
    // Keep the auto-dispose game alive for the whole test.
    container.listen(gameControllerProvider(mode), (_, _) {});
    return _Game(container, mode);
  }

  ProgressRepository progress() => ProgressRepository(statsBox);

  group('classic', () {
    test('starts with full lives, an easy question and a full clock', () {
      final g = start();
      final s = g.s;
      expect(s.mode, GameMode.classic);
      expect(s.phase, GamePhase.answering);
      expect(s.questionNumber, 1);
      expect(s.totalQuestions, isNull);
      expect(s.hasLives, isTrue);
      expect(s.lives, classicLives);
      expect(s.score, 0);
      expect(s.question.difficulty, Difficulty.easy);
      expect(s.timeLimit, GameRules.classic.easyTimeLimit);
      expect(s.remaining, s.timeLimit);
      expect(s.timeFraction, 1);
    });

    test('a correct answer scores with speed bonus and builds the streak', () {
      final g = start();
      g.advance(const Duration(seconds: 5));
      final q = g.s.question;
      g.c.answer(q.correctIndex);

      final s = g.s;
      expect(s.phase, GamePhase.feedback);
      expect(s.lastOutcome, AnswerOutcome.correct);
      expect(s.selectedIndex, q.correctIndex);
      expect(s.lastPoints, 150); // easy: 100 base + 50% speed bonus
      expect(s.score, 150);
      expect(s.streak, 1);
      expect(s.correctCount, 1);
      expect(s.answeredCount, 1);
      expect(s.lives, classicLives);
      expect(s.totalAnswerTime, const Duration(seconds: 5));
      expect(s.lastTimeChange, Duration.zero);
    });

    test('a wrong answer costs a life and resets the streak', () {
      final g = start()
        ..answerRight()
        ..c.continueNow();
      expect(g.s.streak, 1);

      g.answerWrong();
      final s = g.s;
      expect(s.lastOutcome, AnswerOutcome.wrong);
      expect(s.lastPoints, 0);
      expect(s.streak, 0);
      expect(s.bestStreak, 1);
      expect(s.lives, classicLives - 1);
    });

    test('running out of time counts as a miss', () {
      final g = start();
      final limit = g.s.timeLimit;

      g.advance(limit - const Duration(milliseconds: 50));
      expect(g.s.phase, GamePhase.answering);

      g.advance(const Duration(milliseconds: 50));
      final s = g.s;
      expect(s.phase, GamePhase.feedback);
      expect(s.lastOutcome, AnswerOutcome.timeout);
      expect(s.selectedIndex, isNull);
      expect(s.remaining, Duration.zero);
      expect(s.lives, classicLives - 1);
      expect(s.totalAnswerTime, limit);
    });

    test('a single long tick is clamped so a stall cannot eat the clock', () {
      final g = start();
      final before = g.s.remaining;
      g.c.tick(const Duration(seconds: 30));
      expect(before - g.s.remaining, GameRules.classic.maxTickDelta);
      expect(g.s.phase, GamePhase.answering);
    });

    test('pausing freezes the clock and blocks answers', () {
      final g = start();
      g.c.pause();
      final remaining = g.s.remaining;

      g
        ..advance(const Duration(seconds: 20))
        ..answerRight();
      expect(g.s.remaining, remaining);
      expect(g.s.phase, GamePhase.answering);

      g.c.resume();
      g.advance(const Duration(seconds: 1));
      expect(g.s.remaining, remaining - const Duration(seconds: 1));
    });

    test('answers during feedback are ignored', () {
      final g = start();
      final q = g.s.question;
      g.c
        ..answer(q.correctIndex)
        ..answer(q.correctIndex == 0 ? 1 : 0);
      expect(g.s.lastOutcome, AnswerOutcome.correct);
      expect(g.s.lives, classicLives);
    });

    test('out-of-range answers are a programming error', () {
      expect(() => start().c.answer(99), throwsRangeError);
    });

    test('feedback advances to a fresh question automatically', () {
      final g = start();
      final first = g.s.question;
      g
        ..answerRight()
        ..advance(GameRules.classic.correctFeedback);
      final s = g.s;
      expect(s.phase, GamePhase.answering);
      expect(s.questionNumber, 2);
      expect(s.question.id, isNot(first.id));
      expect(s.remaining, s.timeLimit);
      expect(s.questionElapsed, Duration.zero);
      expect(s.lastOutcome, isNull);
      expect(s.selectedIndex, isNull);
    });

    test('difficulty and time limit ramp up as the game goes on', () {
      final g = start();
      final seen = <int, Difficulty>{};
      while (g.s.questionNumber < 20) {
        final s = g.s;
        seen[s.questionNumber] = s.question.difficulty;
        expect(
          s.timeLimit,
          GameRules.classic.timeLimitFor(s.question.difficulty),
        );
        g
          ..answerRight()
          ..c.continueNow();
      }
      expect(seen[5], Difficulty.easy);
      expect(seen[6], Difficulty.medium);
      expect(seen[16], Difficulty.hard);
      expect(g.s.streak, 19);
    });

    test('combo multiplier is applied from the third correct answer', () {
      final g = start();
      final points = <int>[];
      for (var i = 0; i < 3; i++) {
        g.answerRight();
        points.add(g.s.lastPoints);
        g.c.continueNow();
      }
      // Instant easy answers: 200, 200, then x1.5.
      expect(points, [200, 200, 300]);
    });

    test('losing every life ends the game and records result and XP', () {
      final g = start()
        ..answerRight()
        ..c.continueNow();
      for (var i = 0; i < classicLives; i++) {
        g.answerWrong();
        // The last miss still shows feedback before the game ends.
        expect(g.s.phase, GamePhase.feedback);
        g.c.continueNow();
      }

      final s = g.s;
      expect(s.phase, GamePhase.over);
      expect(s.lives, 0);
      final result = s.result!;
      expect(result.mode, GameMode.classic);
      expect(result.score, 200);
      expect(result.correctCount, 1);
      expect(result.answeredCount, 4);
      expect(result.bestStreak, 1);
      expect(result.accuracy, 0.25);
      expect(result.previousBest, 0);
      expect(result.isNewBest, isTrue);
      expect(result.xpGained, 12); // 1 correct ×10 + streak 1 ×2
      expect(result.xpBefore, 0);
      expect(result.dailyStreak, isNull);

      expect(progress().bestScore(GameMode.classic), 200);
      expect(progress().gamesPlayed, 1);
      final tallies = result.categoryTallies.values;
      expect(tallies.fold(0, (sum, t) => sum + t.answered), 4);
      expect(tallies.fold(0, (sum, t) => sum + t.correct), 1);
      final lifetime = progress().snapshot(today);
      expect(lifetime.totalAnswered, 4);
      expect(lifetime.totalCorrect, 1);
      expect(lifetime.bestStreakEver, 1);
      for (final MapEntry(key: category, value: tally)
          in result.categoryTallies.entries) {
        expect(lifetime.tally(category), tally);
      }
      expect(progress().totalXp, 12);
      // The menus see the new progress straight away.
      expect(g.container.read(progressControllerProvider).totalXp, 12);

      // Nothing moves once the game is over.
      g.c
        ..tick(const Duration(milliseconds: 50))
        ..answer(0)
        ..pause();
      expect(g.s.paused, isFalse);
      expect(progress().gamesPlayed, 1);
    });

    test('a lower score in the next game is not a new best', () {
      const rules = GameRules(maxLives: 1);
      final first = start(rules: rules)
        ..answerRight()
        ..c.continueNow()
        ..answerWrong()
        ..c.continueNow();
      expect(first.s.result!.score, 200);

      final second = start(rules: rules)
        ..answerWrong()
        ..c.continueNow();
      final result = second.s.result!;
      expect(result.score, 0);
      expect(result.previousBest, 200);
      expect(result.isNewBest, isFalse);
      expect(result.bestScore, 200);
      expect(result.xpBefore, 12);
      expect(progress().gamesPlayed, 2);
    });
  });

  group('time attack', () {
    test('one shared clock, no lives', () {
      final g = start(mode: GameMode.timeAttack);
      expect(g.s.hasLives, isFalse);
      expect(g.s.timeLimit, GameRules.timeAttack.totalTime);
      expect(g.s.remaining, GameRules.timeAttack.totalTime);
    });

    test('the clock carries over between questions', () {
      final g = start(mode: GameMode.timeAttack)
        ..advance(const Duration(seconds: 10))
        ..answerRight();
      // +1 s bonus for the right answer.
      expect(g.s.remaining, const Duration(seconds: 51));
      expect(g.s.lastTimeChange, const Duration(seconds: 1));
      g.c.continueNow();
      expect(g.s.questionNumber, 2);
      expect(g.s.remaining, const Duration(seconds: 51));
      expect(g.s.questionElapsed, Duration.zero);
    });

    test('wrong answers cost time; the bonus never exceeds the start', () {
      final g = start(mode: GameMode.timeAttack)..answerRight();
      expect(g.s.remaining, GameRules.timeAttack.totalTime, reason: 'capped');
      expect(g.s.lastTimeChange, Duration.zero);
      g
        ..c.continueNow()
        ..answerWrong();
      expect(g.s.remaining, const Duration(seconds: 57));
      expect(g.s.lastTimeChange, const Duration(seconds: -3));
      expect(g.s.lives, 0, reason: 'lives are not used');
      expect(g.s.phase, GamePhase.feedback);
    });

    test('feedback freezes the shared clock', () {
      final g = start(mode: GameMode.timeAttack)..answerWrong();
      final remaining = g.s.remaining;
      g.c.tick(const Duration(milliseconds: 50));
      expect(g.s.remaining, remaining);
    });

    test('speed bonus is judged per question, not on the shared clock', () {
      final g = start(mode: GameMode.timeAttack)
        ..advance(const Duration(seconds: 3))
        ..answerRight();
      // 3 s of a 6 s window: half the speed bonus.
      expect(g.s.lastPoints, 150);
    });

    test('difficulty follows correct answers', () {
      final g = start(mode: GameMode.timeAttack);
      for (var i = 0; i < 6; i++) {
        g
          ..answerWrong()
          ..c.continueNow();
      }
      expect(g.s.question.difficulty, Difficulty.easy);
      for (var i = 0; i < 4; i++) {
        g
          ..answerRight()
          ..c.continueNow();
      }
      expect(g.s.question.difficulty, Difficulty.medium);
    });

    test('the game ends when the clock runs out', () {
      final g = start(mode: GameMode.timeAttack)
        ..answerRight()
        ..c.continueNow()
        ..advance(const Duration(seconds: 60));
      expect(g.s.lastOutcome, AnswerOutcome.timeout);
      g.c.continueNow();
      expect(g.s.phase, GamePhase.over);
      expect(g.s.result!.mode, GameMode.timeAttack);
      expect(progress().bestScore(GameMode.timeAttack), g.s.result!.score);
      expect(progress().bestScore(GameMode.classic), 0);
    });

    test('wrong answers can empty the clock and end the game', () {
      final g = start(mode: GameMode.timeAttack)
        ..advance(const Duration(seconds: 58))
        ..answerWrong();
      expect(g.s.remaining, Duration.zero);
      g.c.continueNow();
      expect(g.s.phase, GamePhase.over);
    });
  });

  group('survival', () {
    test('one life: the first miss ends the game', () {
      final g = start(mode: GameMode.survival);
      expect(g.s.maxLives, 1);
      g
        ..answerRight()
        ..c.continueNow()
        ..answerWrong()
        ..c.continueNow();
      expect(g.s.phase, GamePhase.over);
      expect(g.s.result!.mode, GameMode.survival);
    });

    test('every question has a little less time', () {
      final g = start(mode: GameMode.survival);
      final limits = <Duration>[];
      for (var i = 0; i < 3; i++) {
        limits.add(g.s.timeLimit);
        g
          ..answerRight()
          ..c.continueNow();
      }
      expect(limits, [
        const Duration(milliseconds: 10000),
        const Duration(milliseconds: 9750),
        const Duration(milliseconds: 9500),
      ]);
      expect(g.s.question.difficulty, Difficulty.medium, reason: 'Q4');
    });
  });

  group('daily challenge', () {
    List<String> playDaily(DateTime now) {
      final g = start(mode: GameMode.daily, now: now);
      final ids = <String>[];
      while (g.s.phase != GamePhase.over) {
        ids.add(g.s.question.id);
        g
          ..answerRight()
          ..c.continueNow();
      }
      return ids;
    }

    test('is 15 questions long and gives the completion bonus', () {
      final g = start(mode: GameMode.daily);
      expect(g.s.totalQuestions, 15);
      var answered = 0;
      while (g.s.phase != GamePhase.over) {
        g
          ..answerRight()
          ..c.continueNow();
        answered++;
      }
      expect(answered, 15);
      final result = g.s.result!;
      expect(result.correctCount, 15);
      expect(
        result.xpGained,
        15 * 10 + 15 * 2 + Progression.dailyCompletionBonus,
      );
      expect(result.dailyStreak, 1);
      expect(progress().dailyScore(today), result.score);
    });

    test('everyone gets the same questions on the same day', () {
      final morning = playDaily(DateTime(2026, 11, 20, 7));
      final evening = playDaily(DateTime(2026, 11, 20, 22));
      final tomorrow = playDaily(DateTime(2026, 11, 21, 7));
      expect(morning, evening);
      expect(morning.toSet(), hasLength(15), reason: 'no repeats');
      expect(tomorrow, isNot(morning));
    });

    test("does not use the shared engine or the player's history", () {
      final container = ProviderContainer(
        overrides: [
          statsBoxProvider.overrideWithValue(statsBox),
          questionBankProvider.overrideWithValue(bank),
          clockProvider.overrideWithValue(() => today),
          // Reading either of these would throw and fail the test.
          questionEngineProvider.overrideWith(
            (ref) => throw StateError('shared engine used'),
          ),
          questionHistoryBoxProvider.overrideWith(
            (ref) => throw StateError('history used'),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(gameControllerProvider(GameMode.daily), (_, _) {});
      final g = _Game(container, GameMode.daily);
      while (g.s.phase != GamePhase.over) {
        g
          ..answerRight()
          ..c.continueNow();
      }
      expect(g.s.result!.correctCount, 15);
    });

    test('quitting ends and records the attempt', () {
      final g = start(mode: GameMode.daily)
        ..answerRight()
        ..c.continueNow()
        ..c.pause()
        ..c.endNow();
      expect(g.s.phase, GamePhase.over);
      expect(g.s.paused, isFalse);
      expect(g.s.result!.answeredCount, 1);
      expect(progress().dailyScore(today), g.s.result!.score);
    });

    test('a game started before midnight counts for the day it started', () {
      final g = start(mode: GameMode.daily, now: DateTime(2026, 11, 20, 23));
      g.c.endNow();
      expect(progress().dailyScore(DateTime(2026, 11, 20)), isNotNull);
      expect(progress().dailyScore(DateTime(2026, 11, 21)), isNull);
    });
  });

  group('answer log (for leaderboard verification)', () {
    test('records each answer, its question and the time taken', () {
      final g = start();
      final first = g.s.question;
      g.advance(const Duration(milliseconds: 1500));
      g.answerRight();
      g.c.continueNow();
      final second = g.s.question;
      g.advance(const Duration(milliseconds: 700));
      g.answerWrong();
      g.c.continueNow();
      final third = g.s.question;
      final thirdLimit = g.s.timeLimit;
      g.advance(thirdLimit + const Duration(milliseconds: 50));

      expect(g.s.answers, hasLength(3));
      expect(g.s.answers[0].questionId, first.id);
      expect(g.s.answers[0].answer, first.correctAnswer);
      expect(g.s.answers[0].elapsed, const Duration(milliseconds: 1500));
      expect(g.s.answers[1].questionId, second.id);
      expect(g.s.answers[1].answer, isNot(second.correctAnswer));
      expect(second.options, contains(g.s.answers[1].answer));
      expect(g.s.answers[2].questionId, third.id);
      expect(g.s.answers[2].answer, isNull, reason: 'timeout');
      expect(g.s.answers[2].elapsed, greaterThanOrEqualTo(thirdLimit));
    });

    test('the result carries the log and the start time', () {
      final g = start();
      for (var i = 0; i < classicLives; i++) {
        g.answerWrong();
        g.c.continueNow();
      }
      final result = g.s.result!;
      expect(result.answers, hasLength(classicLives));
      expect(result.startedAt, today);
    });
  });

  group('power-ups', () {
    Wallet some({int coins = 0}) =>
        Wallet(coins: coins, items: {for (final p in PowerUp.values) p: 2});
    int left(_Game g, PowerUp p) =>
        g.container.read(walletControllerProvider).wallet.count(p);

    test('none can be used without any in the wallet', () {
      final g = start();
      for (final p in PowerUp.inQuestion) {
        expect(g.c.canUse(p), isFalse, reason: p.id);
        expect(g.c.usePowerUp(p), isFalse);
      }
      expect(g.s.powerUpsUsed, isEmpty);
    });

    test('50/50 hides two wrong answers, which then cannot be picked', () {
      final g = start(wallet: some());
      expect(g.c.usePowerUp(PowerUp.fiftyFifty), isTrue);
      final s = g.s;
      expect(s.hiddenOptions, hasLength(2));
      expect(s.hiddenOptions, isNot(contains(s.question.correctIndex)));
      expect(left(g, PowerUp.fiftyFifty), 1);
      // Once per question.
      expect(g.c.canUse(PowerUp.fiftyFifty), isFalse);
      g.c.answer(s.hiddenOptions.first);
      expect(g.s.phase, GamePhase.answering, reason: 'hidden: ignored');
      g.answerRight();
      expect(g.s.answers.single.powerUps, [PowerUp.fiftyFifty]);
    });

    test('a time freeze stops the clock for 5 seconds', () {
      final g = start(wallet: some());
      g.advance(const Duration(seconds: 1));
      final before = g.s.remaining;
      g.c.usePowerUp(PowerUp.freeze);
      g.advance(GamePowerUps.freezeDuration);
      expect(g.s.remaining, before);
      expect(g.s.isFrozen, isFalse);
      g.advance(const Duration(seconds: 1));
      expect(g.s.remaining, before - const Duration(seconds: 1));
      g.answerRight();
      // The frozen time is not part of the answer time.
      expect(g.s.answers.single.elapsed, const Duration(seconds: 2));
    });

    test('skip: no points, no life lost, combo kept, not counted', () {
      final g = start(wallet: some())
        ..answerRight()
        ..c.continueNow()
        ..answerRight()
        ..c.continueNow();
      final before = g.s;
      expect(g.c.usePowerUp(PowerUp.skip), isTrue);
      final s = g.s;
      expect(s.lastOutcome, AnswerOutcome.skipped);
      expect(s.score, before.score);
      expect(s.lives, before.lives);
      expect(s.streak, 2);
      expect(s.answeredCount, 2);
      expect(s.answers.last.answer, isNull);
      expect(s.answers.last.skipped, isTrue);
      g.c.continueNow();
      expect(g.s.questionNumber, 4, reason: 'the skipped one was question 3');
    });

    test('an Extra life is offered at game over, once, and keeps going', () {
      final g = start(mode: GameMode.survival, wallet: some());
      g
        ..answerWrong()
        ..c.continueNow();
      expect(g.s.phase, GamePhase.lastChance);
      expect(g.s.result, isNull);
      expect(g.c.revive(), isTrue);
      expect(g.s.phase, GamePhase.answering);
      expect(g.s.lives, 1);
      expect(g.s.questionNumber, 2);
      expect(g.s.revivedAt, [1]);
      expect(left(g, PowerUp.revive), 1);
      g
        ..answerWrong()
        ..c.continueNow();
      expect(g.s.phase, GamePhase.over, reason: 'only one per game');
      expect(g.s.result!.revivedAt, [1]);
      expect(g.s.result!.powerUpsUsed, {PowerUp.revive: 1});
    });

    test('turning the Extra life down ends the game', () {
      final g = start(mode: GameMode.survival, wallet: some());
      g
        ..answerWrong()
        ..c.continueNow()
        ..c.declineRevive();
      expect(g.s.phase, GamePhase.over);
      expect(g.s.result!.revivedAt, isEmpty);
      expect(left(g, PowerUp.revive), 2);
    });

    test('offered with enough coins to buy one, not otherwise', () {
      final rich = start(
        mode: GameMode.survival,
        wallet: Wallet(coins: PowerUp.revive.price),
      );
      rich
        ..answerWrong()
        ..c.continueNow();
      expect(rich.s.phase, GamePhase.lastChance);
      expect(rich.c.revive(), isFalse, reason: 'has to buy one first');
    });

    test('a revive on the shared clock puts time back', () {
      final g = start(mode: GameMode.timeAttack, wallet: some());
      g.advance(GameRules.timeAttack.totalTime! + const Duration(seconds: 1));
      g.c.continueNow();
      expect(g.s.phase, GamePhase.lastChance);
      g.c.revive();
      expect(g.s.remaining, GamePowerUps.reviveTime);
    });

    test('a finished daily cannot be extended', () {
      final g = start(
        mode: GameMode.daily,
        wallet: some(),
        rules: const GameRules(questionCount: 2),
      );
      g
        ..answerRight()
        ..c.continueNow()
        ..answerWrong()
        ..c.continueNow();
      expect(g.s.phase, GamePhase.over);
    });
  });
}
