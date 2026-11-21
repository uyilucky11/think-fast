import '../../game/domain/game_mode.dart';
import '../../questions/domain/question.dart';
import 'progression.dart';

/// Right and total answers for one question category.
typedef CategoryTally = ({int correct, int answered});

/// Everything the menus and stats screen show about the player's progress.
class PlayerProgress {
  const PlayerProgress({
    required this.totalXp,
    required this.gamesPlayed,
    required this.bestScores,
    required this.dailyStreak,
    required this.todayDailyScore,
    this.totalCorrect = 0,
    this.totalAnswered = 0,
    this.bestStreakEver = 0,
    this.longestDailyStreak = 0,
    this.dailiesPlayed = 0,
    this.categoryTallies = const {},
  });

  final int totalXp;
  final int gamesPlayed;
  final Map<GameMode, int> bestScores;

  /// Consecutive days with a finished daily challenge, still alive today
  /// (0 once a day has been missed).
  final int dailyStreak;

  /// Today's daily challenge score, or null if not played yet.
  final int? todayDailyScore;

  final int totalCorrect;
  final int totalAnswered;

  /// Longest run of correct answers in any single game.
  final int bestStreakEver;
  final int longestDailyStreak;
  final int dailiesPlayed;
  final Map<QuestionCategory, CategoryTally> categoryTallies;

  bool get playedDailyToday => todayDailyScore != null;

  int bestScore(GameMode mode) => bestScores[mode] ?? 0;

  LevelProgress get level => Progression.progressFor(totalXp);

  /// 0–1, or null before any question was answered.
  double? get accuracy =>
      totalAnswered == 0 ? null : totalCorrect / totalAnswered;

  CategoryTally tally(QuestionCategory category) =>
      categoryTallies[category] ?? (correct: 0, answered: 0);
}
