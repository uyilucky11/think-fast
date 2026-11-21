import 'dart:math';

import '../../game/domain/game_mode.dart';

/// Where a player stands within their current level.
typedef LevelProgress = ({
  int level,
  int xpIntoLevel,
  int xpForNextLevel,
  double fraction,
});

/// XP and level maths. Pure so it can be unit-tested and reused by the
/// server-side validation planned for Phase 6.
abstract final class Progression {
  /// Total XP needed to reach [level] (level 1 starts at 0).
  ///
  /// Each level costs 100 XP more than the previous one:
  /// level 2 at 100, 3 at 300, 4 at 600, 5 at 1000…
  static int xpToReachLevel(int level) {
    if (level <= 1) return 0;
    return 50 * (level - 1) * level;
  }

  static int levelForXp(int xp) {
    if (xp <= 0) return 1;
    // Solve 50·(L−1)·L ≤ xp for the largest L, then correct any rounding.
    var level = ((1 + sqrt(1 + 0.08 * xp)) / 2).floor();
    while (xpToReachLevel(level + 1) <= xp) {
      level++;
    }
    while (level > 1 && xpToReachLevel(level) > xp) {
      level--;
    }
    return level;
  }

  static LevelProgress progressFor(int xp) {
    final level = levelForXp(xp);
    final start = xpToReachLevel(level);
    final span = xpToReachLevel(level + 1) - start;
    final into = max(0, xp) - start;
    return (
      level: level,
      xpIntoLevel: into,
      xpForNextLevel: span,
      fraction: into / span,
    );
  }

  /// Bonus for finishing the daily challenge.
  static const int dailyCompletionBonus = 50;

  /// XP earned by a finished game: 10 per correct answer, 2 per answer in
  /// the best streak, plus a completion bonus for the daily challenge.
  static int xpForGame({
    required GameMode mode,
    required int correctCount,
    required int bestStreak,
  }) {
    final base = correctCount * 10 + bestStreak * 2;
    return base + (mode == GameMode.daily ? dailyCompletionBonus : 0);
  }
}
