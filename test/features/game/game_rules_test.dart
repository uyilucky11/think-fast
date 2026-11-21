import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_rules.dart';
import 'package:think_fast/features/questions/domain/question.dart';

void main() {
  const rules = GameRules.classic;

  test('difficulty ramps from easy to medium to hard', () {
    expect(
      rules.difficultyFor(questionNumber: 1, correctCount: 0),
      Difficulty.easy,
    );
    expect(
      rules.difficultyFor(questionNumber: 5, correctCount: 0),
      Difficulty.easy,
    );
    expect(
      rules.difficultyFor(questionNumber: 6, correctCount: 0),
      Difficulty.medium,
    );
    expect(
      rules.difficultyFor(questionNumber: 15, correctCount: 0),
      Difficulty.medium,
    );
    expect(
      rules.difficultyFor(questionNumber: 16, correctCount: 0),
      Difficulty.hard,
    );
    expect(
      rules.difficultyFor(questionNumber: 500, correctCount: 0),
      Difficulty.hard,
    );
  });

  test('harder questions get more time', () {
    expect(
      rules.timeLimitFor(Difficulty.easy),
      lessThan(rules.timeLimitFor(Difficulty.medium)),
    );
    expect(
      rules.timeLimitFor(Difficulty.medium),
      lessThan(rules.timeLimitFor(Difficulty.hard)),
    );
  });

  test('combo multiplier tiers', () {
    expect(GameRules.comboMultiplier(0), 1);
    expect(GameRules.comboMultiplier(2), 1);
    expect(GameRules.comboMultiplier(3), 1.5);
    expect(GameRules.comboMultiplier(5), 1.5);
    expect(GameRules.comboMultiplier(6), 2);
    expect(GameRules.comboMultiplier(9), 2);
    expect(GameRules.comboMultiplier(10), 3);
    expect(GameRules.comboMultiplier(99), 3);
  });

  group('pointsFor', () {
    const limit = Duration(seconds: 10);

    int points(Difficulty d, Duration remaining, int streak) =>
        GameRules.pointsFor(
          difficulty: d,
          remaining: remaining,
          timeLimit: limit,
          streak: streak,
        );

    test('instant answer doubles the base, last-moment answer earns base', () {
      expect(points(Difficulty.easy, limit, 1), 200);
      expect(points(Difficulty.easy, Duration.zero, 1), 100);
      expect(points(Difficulty.medium, limit, 1), 400);
      expect(points(Difficulty.hard, Duration.zero, 1), 300);
    });

    test('speed bonus is proportional to time left', () {
      expect(points(Difficulty.easy, const Duration(seconds: 5), 1), 150);
      expect(points(Difficulty.hard, const Duration(seconds: 3), 1), 390);
    });

    test('combo multiplies the whole award', () {
      expect(points(Difficulty.easy, const Duration(seconds: 5), 3), 225);
      expect(points(Difficulty.easy, const Duration(seconds: 5), 6), 300);
      expect(points(Difficulty.easy, const Duration(seconds: 5), 10), 450);
    });

    test('out-of-range remaining time is clamped', () {
      expect(points(Difficulty.easy, const Duration(seconds: 30), 1), 200);
      expect(points(Difficulty.easy, const Duration(seconds: -3), 1), 100);
      expect(
        GameRules.pointsFor(
          difficulty: Difficulty.easy,
          remaining: Duration.zero,
          timeLimit: Duration.zero,
          streak: 1,
        ),
        100,
      );
    });
  });

  test('wrong answers are shown longer, longest with an explanation', () {
    final correct = rules.feedbackFor(correct: true, hasExplanation: true);
    final wrong = rules.feedbackFor(correct: false, hasExplanation: false);
    final explained = rules.feedbackFor(correct: false, hasExplanation: true);
    expect(correct, lessThan(wrong));
    expect(wrong, lessThan(explained));
  });

  group('modes', () {
    test('every mode has rules and a way to end', () {
      for (final mode in GameMode.values) {
        final r = GameRules.forMode(mode);
        expect(
          r.hasLives || r.hasSharedClock || r.questionCount != null,
          isTrue,
          reason: mode.name,
        );
      }
    });

    test('time attack ramps by correct answers, not question number', () {
      const r = GameRules.timeAttack;
      expect(r.hasLives, isFalse);
      expect(r.totalTime, const Duration(seconds: 60));
      expect(
        r.difficultyFor(questionNumber: 50, correctCount: 0),
        Difficulty.easy,
      );
      expect(
        r.difficultyFor(questionNumber: 5, correctCount: 4),
        Difficulty.medium,
      );
      expect(
        r.difficultyFor(questionNumber: 12, correctCount: 11),
        Difficulty.hard,
      );
    });

    test('survival has one life and a shrinking clock with a floor', () {
      const r = GameRules.survival;
      expect(r.maxLives, 1);
      final first = r.timeLimitFor(Difficulty.easy);
      final fifth = r.timeLimitFor(Difficulty.easy, questionNumber: 5);
      expect(first - fifth, const Duration(seconds: 1));
      expect(
        r.timeLimitFor(Difficulty.hard, questionNumber: 1000),
        r.minTimeLimit,
      );
      expect(
        r.difficultyFor(questionNumber: 4, correctCount: 0),
        Difficulty.medium,
      );
      expect(
        r.difficultyFor(questionNumber: 10, correctCount: 0),
        Difficulty.hard,
      );
    });

    test('daily is 15 questions: 5 easy, 5 medium, 5 hard', () {
      const r = GameRules.daily;
      expect(r.questionCount, 15);
      final counts = <Difficulty, int>{};
      for (var q = 1; q <= 15; q++) {
        final d = r.difficultyFor(questionNumber: q, correctCount: 0);
        counts[d] = (counts[d] ?? 0) + 1;
      }
      expect(counts, {
        Difficulty.easy: 5,
        Difficulty.medium: 5,
        Difficulty.hard: 5,
      });
    });

    test('mode names round-trip for routes', () {
      for (final mode in GameMode.values) {
        expect(GameMode.tryParse(mode.name), mode);
      }
      expect(GameMode.tryParse('nope'), isNull);
      expect(GameMode.tryParse(null), isNull);
    });
  });
}
