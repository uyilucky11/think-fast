import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/progress/domain/progress_merge.dart';

void main() {
  group('ProgressMerge', () {
    test('takes the larger value of every counter, never a sum', () {
      final merged = ProgressMerge.merge(
        {'total_xp': 500, 'games_played': 10, 'best_score_classic': 900},
        {'total_xp': 300, 'games_played': 12, 'best_score_survival': 400},
      );
      expect(merged, {
        'total_xp': 500,
        'games_played': 12,
        'best_score_classic': 900,
        'best_score_survival': 400,
      });
    });

    test('the daily streak travels with the more recent daily', () {
      final merged = ProgressMerge.merge(
        {'daily_last': '2026-11-20', 'daily_streak': 2},
        {'daily_last': '2026-11-18', 'daily_streak': 9},
      );
      expect(merged['daily_last'], '2026-11-20');
      expect(merged['daily_streak'], 2, reason: 'the 9-day streak had ended');

      final sameDay = ProgressMerge.merge(
        {'daily_last': '2026-11-20', 'daily_streak': 2},
        {'daily_last': '2026-11-20', 'daily_streak': 5},
      );
      expect(sameDay['daily_streak'], 5);
    });

    test('a newer reset wins outright over an older copy', () {
      final merged = ProgressMerge.merge(
        {'reset_epoch': 1, 'total_xp': 20},
        {'total_xp': 5000, 'games_played': 80, 'best_score_classic': 9000},
      );
      expect(merged, {'reset_epoch': 1, 'total_xp': 20});

      // And from the other side.
      expect(ProgressMerge.merge({'total_xp': 5000}, {'reset_epoch': 2}), {
        'reset_epoch': 2,
      });
    });

    test(
      'daily attempts survive even a reset, so dailies cannot be replayed',
      () {
        final merged = ProgressMerge.merge(
          {'reset_epoch': 1},
          {'daily_score_2026-11-20': 700, 'total_xp': 90},
        );
        expect(merged, {'reset_epoch': 1, 'daily_score_2026-11-20': 700});
      },
    );

    test('is symmetric and idempotent', () {
      final a = <String, Object>{
        'total_xp': 10,
        'daily_last': '2026-11-19',
        'daily_streak': 1,
        'daily_score_2026-11-19': 300,
      };
      final b = <String, Object>{
        'total_xp': 40,
        'daily_last': '2026-11-20',
        'daily_streak': 2,
        'daily_score_2026-11-20': 500,
      };
      final ab = ProgressMerge.merge(a, b);
      expect(ProgressMerge.sameRecords(ab, ProgressMerge.merge(b, a)), isTrue);
      expect(
        ProgressMerge.sameRecords(ab, ProgressMerge.merge(ab, ab)),
        isTrue,
      );
      expect(ProgressMerge.sameRecords(ab, ProgressMerge.merge(ab, b)), isTrue);
    });
  });
}
