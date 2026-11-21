import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/storage/local_storage.dart';
import '../../game/domain/game_mode.dart';
import '../../questions/domain/question.dart';
import '../domain/daily_date.dart';
import '../domain/player_progress.dart';
import '../domain/progress_merge.dart';

/// What changed when a game was recorded.
typedef RecordedGame = ({int previousBest, int xpBefore, int? dailyStreak});

/// Persists the player's records on the device: best score per mode, XP,
/// lifetime answer stats and daily-challenge history.
class ProgressRepository {
  ProgressRepository(this._box);

  static const String gamesPlayedKey = 'games_played';
  static const String totalXpKey = 'total_xp';
  static const String dailyLastKey = 'daily_last';
  static const String dailyStreakKey = 'daily_streak';
  static const String longestDailyStreakKey = 'daily_streak_longest';
  static const String dailiesPlayedKey = 'dailies_played';
  static const String totalCorrectKey = 'total_correct';
  static const String totalAnsweredKey = 'total_answered';
  static const String bestStreakEverKey = 'best_streak_ever';

  /// Bumped by every reset so that older copies (e.g. in the cloud) lose
  /// to the reset when synced. See [ProgressMerge].
  static const String resetEpochKey = ProgressMerge.resetEpochKey;

  /// Daily scores older than this are left out of cloud sync.
  static const int syncedDailyDays = 30;

  /// The single best score stored before modes existed (Phase 3). Read as
  /// the Classic best so nobody loses their record.
  static const String legacyBestScoreKey = 'best_score';

  static String bestScoreKey(GameMode mode) => 'best_score_${mode.name}';

  static String dailyScoreKey(DateTime day) =>
      'daily_score_${DailyDate.key(day)}';

  static String categoryCorrectKey(QuestionCategory category) =>
      'category_correct_${category.name}';

  static String categoryAnsweredKey(QuestionCategory category) =>
      'category_answered_${category.name}';

  final Box<dynamic> _box;

  int bestScore(GameMode mode) {
    final best = _readInt(bestScoreKey(mode));
    if (mode != GameMode.classic) return best;
    final legacy = _readInt(legacyBestScoreKey);
    return legacy > best ? legacy : best;
  }

  int get gamesPlayed => _readInt(gamesPlayedKey);

  int get totalXp => _readInt(totalXpKey);

  int? dailyScore(DateTime day) {
    final value = _box.get(dailyScoreKey(day));
    return value is int && value >= 0 ? value : null;
  }

  /// The daily streak as seen on [today]. It stays alive until the end of
  /// the day after the last finished challenge.
  int dailyStreak(DateTime today) {
    final last = _lastDailyDay;
    if (last == null) return 0;
    final alive =
        DailyDate.key(last) == DailyDate.key(today) ||
        DailyDate.isNextDay(last, today);
    return alive ? _readInt(dailyStreakKey) : 0;
  }

  PlayerProgress snapshot(DateTime today) => PlayerProgress(
    totalXp: totalXp,
    gamesPlayed: gamesPlayed,
    bestScores: {for (final mode in GameMode.values) mode: bestScore(mode)},
    dailyStreak: dailyStreak(today),
    todayDailyScore: dailyScore(today),
    totalCorrect: _readInt(totalCorrectKey),
    totalAnswered: _readInt(totalAnsweredKey),
    bestStreakEver: _readInt(bestStreakEverKey),
    longestDailyStreak: _readInt(longestDailyStreakKey),
    dailiesPlayed: _readInt(dailiesPlayedKey),
    categoryTallies: {
      for (final category in QuestionCategory.values)
        category: (
          correct: _readInt(categoryCorrectKey(category)),
          answered: _readInt(categoryAnsweredKey(category)),
        ),
    },
  );

  /// Records a finished game. [day] is the day the game was started on,
  /// which decides which daily challenge it counts for.
  RecordedGame recordGame({
    required GameMode mode,
    required int score,
    required int xp,
    required DateTime day,
    int correct = 0,
    int answered = 0,
    int bestStreak = 0,
    Map<QuestionCategory, CategoryTally> categoryTallies = const {},
  }) {
    final previousBest = bestScore(mode);
    final xpBefore = totalXp;
    final updates = <String, Object>{
      gamesPlayedKey: gamesPlayed + 1,
      totalXpKey: xpBefore + xp,
      totalCorrectKey: _readInt(totalCorrectKey) + correct,
      totalAnsweredKey: _readInt(totalAnsweredKey) + answered,
      if (score > previousBest) bestScoreKey(mode): score,
      if (bestStreak > _readInt(bestStreakEverKey))
        bestStreakEverKey: bestStreak,
      for (final MapEntry(key: category, value: tally)
          in categoryTallies.entries) ...{
        categoryCorrectKey(category):
            _readInt(categoryCorrectKey(category)) + tally.correct,
        categoryAnsweredKey(category):
            _readInt(categoryAnsweredKey(category)) + tally.answered,
      },
    };

    int? streak;
    if (mode == GameMode.daily) {
      final last = _lastDailyDay;
      if (last != null && DailyDate.key(last) == DailyDate.key(day)) {
        streak = _readInt(dailyStreakKey);
      } else if (last != null && DailyDate.isNextDay(last, day)) {
        streak = _readInt(dailyStreakKey) + 1;
      } else {
        streak = 1;
      }
      updates[dailyScoreKey(day)] = score;
      updates[dailyLastKey] = DailyDate.key(day);
      updates[dailyStreakKey] = streak;
      updates[dailiesPlayedKey] = _readInt(dailiesPlayedKey) + 1;
      if (streak > _readInt(longestDailyStreakKey)) {
        updates[longestDailyStreakKey] = streak;
      }
    }

    // Hive updates its in-memory copy synchronously; the write completes in
    // the background and any failure surfaces through the zone error handler.
    unawaited(_box.putAll(updates));
    return (
      previousBest: previousBest,
      xpBefore: xpBefore,
      dailyStreak: streak,
    );
  }

  /// Adds bonus XP earned outside a game (the "double XP" reward). Returns
  /// the new total.
  int addBonusXp(int xp) {
    if (xp <= 0) return totalXp;
    final total = totalXp + xp;
    unawaited(_box.put(totalXpKey, total));
    return total;
  }

  /// Deletes every record (best scores, XP, stats, daily history), except
  /// that [today]'s daily attempt stays used: a reset must not become a way
  /// to replay the daily challenge.
  Future<void> reset(DateTime today) async {
    final todayScore = dailyScore(today);
    final epoch = _readInt(resetEpochKey) + 1;
    await _box.clear();
    await _box.putAll({
      resetEpochKey: epoch,
      dailyScoreKey(today): ?todayScore,
    });
  }

  /// Every record worth syncing, as flat key/value pairs (see
  /// [ProgressMerge]). The pre-modes best score is folded into Classic, and
  /// daily scores older than [syncedDailyDays] are left out.
  Map<String, Object> exportRecords(DateTime today) {
    final oldestDaily = DailyDate.key(
      DailyDate.dayOf(today).subtract(const Duration(days: syncedDailyDays)),
    );
    final records = <String, Object>{};
    for (final key in _box.keys) {
      if (key is! String || key == legacyBestScoreKey) continue;
      final value = _box.get(key);
      if (key == dailyLastKey) {
        if (value is String) records[key] = value;
        continue;
      }
      if (!_isSyncedCounter(key) || value is! int || value < 0) continue;
      if (key.startsWith(ProgressMerge.dailyScorePrefix) &&
          key
                  .substring(ProgressMerge.dailyScorePrefix.length)
                  .compareTo(oldestDaily) <
              0) {
        continue;
      }
      records[key] = value;
    }
    final classic = bestScore(GameMode.classic);
    if (classic > 0) records[bestScoreKey(GameMode.classic)] = classic;
    return records;
  }

  /// Replaces the stored records with [records] (the result of a merge).
  /// Unknown keys and invalid values are ignored. The in-memory copy changes
  /// immediately; the returned future completes when it is on disk.
  Future<void> applyRecords(Map<String, Object> records) {
    final valid = <String, Object>{
      for (final MapEntry(:key, :value) in records.entries)
        if ((key == dailyLastKey && value is String) ||
            (_isSyncedCounter(key) && value is int && value >= 0))
          key: value,
    };
    final stale = [
      for (final key in _box.keys)
        if (key is String && _isRecordKey(key) && !valid.containsKey(key)) key,
    ];
    // Both calls update Hive's memory synchronously, so no game can be
    // recorded in between.
    return Future.wait([_box.deleteAll(stale), _box.putAll(valid)]);
  }

  static const Set<String> _counterKeys = {
    gamesPlayedKey,
    totalXpKey,
    dailyStreakKey,
    longestDailyStreakKey,
    dailiesPlayedKey,
    totalCorrectKey,
    totalAnsweredKey,
    bestStreakEverKey,
    resetEpochKey,
  };

  static bool _isSyncedCounter(String key) =>
      _counterKeys.contains(key) ||
      key.startsWith('best_score_') ||
      key.startsWith(ProgressMerge.dailyScorePrefix) ||
      key.startsWith('category_correct_') ||
      key.startsWith('category_answered_');

  static bool _isRecordKey(String key) =>
      key == dailyLastKey || key == legacyBestScoreKey || _isSyncedCounter(key);

  DateTime? get _lastDailyDay {
    final value = _box.get(dailyLastKey);
    return value is String ? DateTime.tryParse(value) : null;
  }

  int _readInt(String key) {
    final value = _box.get(key);
    return value is int && value >= 0 ? value : 0;
  }
}

final progressRepositoryProvider = Provider<ProgressRepository>(
  (ref) => ProgressRepository(ref.watch(statsBoxProvider)),
);
