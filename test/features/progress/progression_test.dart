import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/progress/domain/daily_date.dart';
import 'package:think_fast/features/progress/domain/progression.dart';

void main() {
  group('levels', () {
    test('thresholds grow by 100 XP per level', () {
      expect(Progression.xpToReachLevel(1), 0);
      expect(Progression.xpToReachLevel(2), 100);
      expect(Progression.xpToReachLevel(3), 300);
      expect(Progression.xpToReachLevel(4), 600);
      expect(Progression.xpToReachLevel(5), 1000);
    });

    test('levelForXp matches the thresholds exactly at every boundary', () {
      for (var level = 1; level < 200; level++) {
        final start = Progression.xpToReachLevel(level);
        expect(Progression.levelForXp(start), level, reason: 'at $start');
        if (start > 0) {
          expect(Progression.levelForXp(start - 1), level - 1);
        }
      }
      expect(Progression.levelForXp(-50), 1);
    });

    test('progressFor reports the position inside the level', () {
      final p = Progression.progressFor(350);
      expect(p.level, 3);
      expect(p.xpIntoLevel, 50);
      expect(p.xpForNextLevel, 300);
      expect(p.fraction, closeTo(50 / 300, 1e-9));
      expect(Progression.progressFor(0).fraction, 0);
    });
  });

  test('XP rewards correct answers, streaks and finishing the daily', () {
    expect(
      Progression.xpForGame(
        mode: GameMode.classic,
        correctCount: 7,
        bestStreak: 4,
      ),
      78,
    );
    expect(
      Progression.xpForGame(
        mode: GameMode.daily,
        correctCount: 0,
        bestStreak: 0,
      ),
      Progression.dailyCompletionBonus,
    );
  });

  group('DailyDate', () {
    test('key and seed depend only on the calendar day', () {
      final morning = DateTime(2026, 3, 7, 0, 1);
      final night = DateTime(2026, 3, 7, 23, 59);
      expect(DailyDate.key(morning), '2026-03-07');
      expect(DailyDate.key(night), '2026-03-07');
      expect(DailyDate.seed(morning), 20260307);
      expect(DailyDate.seed(night), DailyDate.seed(morning));
    });

    test('isNextDay handles month and year ends', () {
      expect(
        DailyDate.isNextDay(DateTime(2026, 1, 31, 22), DateTime(2026, 2, 1, 1)),
        isTrue,
      );
      expect(
        DailyDate.isNextDay(DateTime(2026, 12, 31), DateTime(2027, 1, 1)),
        isTrue,
      );
      expect(
        DailyDate.isNextDay(DateTime(2026, 5, 1), DateTime(2026, 5, 3)),
        isFalse,
      );
      expect(
        DailyDate.isNextDay(DateTime(2026, 5, 1, 1), DateTime(2026, 5, 1, 23)),
        isFalse,
      );
    });
  });
}
