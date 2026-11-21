import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';
import 'package:think_fast/features/questions/domain/question.dart';

import '../../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> box;

  setUp(() async {
    dir = await initTestHive();
    box = await openMemoryBox();
  });
  tearDown(() => disposeTestHive(dir));

  final day1 = DateTime(2026, 11, 20, 9);
  final day2 = DateTime(2026, 11, 21, 18);
  final day4 = DateTime(2026, 11, 23, 8);

  test('starts empty', () {
    final repo = ProgressRepository(box);
    final snapshot = repo.snapshot(day1);
    expect(snapshot.totalXp, 0);
    expect(snapshot.gamesPlayed, 0);
    expect(snapshot.dailyStreak, 0);
    expect(snapshot.playedDailyToday, isFalse);
    for (final mode in GameMode.values) {
      expect(snapshot.bestScore(mode), 0);
    }
    expect(snapshot.level.level, 1);
  });

  test('keeps a separate best score per mode, plus XP and games', () {
    final repo = ProgressRepository(box);
    var r = repo.recordGame(
      mode: GameMode.classic,
      score: 500,
      xp: 40,
      day: day1,
    );
    expect(r.previousBest, 0);
    expect(r.xpBefore, 0);
    expect(r.dailyStreak, isNull);

    r = repo.recordGame(
      mode: GameMode.timeAttack,
      score: 300,
      xp: 30,
      day: day1,
    );
    expect(r.previousBest, 0, reason: 'time attack has its own best');
    expect(r.xpBefore, 40);

    r = repo.recordGame(mode: GameMode.classic, score: 200, xp: 10, day: day1);
    expect(r.previousBest, 500);

    // Persisted in the box, so a new repository sees the same values.
    final reread = ProgressRepository(box).snapshot(day1);
    expect(reread.bestScore(GameMode.classic), 500);
    expect(reread.bestScore(GameMode.timeAttack), 300);
    expect(reread.bestScore(GameMode.survival), 0);
    expect(reread.totalXp, 80);
    expect(reread.gamesPlayed, 3);
  });

  test('the Phase 3 best score carries over to Classic', () async {
    await box.put(ProgressRepository.legacyBestScoreKey, 1200);
    final repo = ProgressRepository(box);
    expect(repo.bestScore(GameMode.classic), 1200);
    expect(repo.bestScore(GameMode.survival), 0);
    final r = repo.recordGame(
      mode: GameMode.classic,
      score: 900,
      xp: 0,
      day: day1,
    );
    expect(r.previousBest, 1200);
    expect(repo.bestScore(GameMode.classic), 1200);
  });

  test('daily scores are stored per day and build a streak', () {
    final repo = ProgressRepository(box);
    expect(repo.dailyScore(day1), isNull);

    var r = repo.recordGame(mode: GameMode.daily, score: 800, xp: 1, day: day1);
    expect(r.dailyStreak, 1);
    expect(repo.dailyScore(day1), 800);
    expect(repo.dailyScore(day2), isNull);
    expect(repo.dailyStreak(day1), 1);
    // Still alive the next day, before playing.
    expect(repo.dailyStreak(day2), 1);

    r = repo.recordGame(mode: GameMode.daily, score: 600, xp: 1, day: day2);
    expect(r.dailyStreak, 2);
    expect(repo.dailyStreak(day2), 2);

    // A missed day breaks the streak...
    expect(repo.dailyStreak(day4), 0);
    // ...and the next challenge starts a new one.
    r = repo.recordGame(mode: GameMode.daily, score: 100, xp: 1, day: day4);
    expect(r.dailyStreak, 1);
  });

  test('ignores corrupt values', () async {
    await box.putAll({
      ProgressRepository.bestScoreKey(GameMode.classic): 'lots',
      ProgressRepository.gamesPlayedKey: -4,
      ProgressRepository.totalXpKey: 3.5,
      ProgressRepository.dailyLastKey: 'not a date',
      ProgressRepository.dailyStreakKey: 9,
      ProgressRepository.dailyScoreKey(day1): 'x',
    });
    final snapshot = ProgressRepository(box).snapshot(day1);
    expect(snapshot.bestScore(GameMode.classic), 0);
    expect(snapshot.gamesPlayed, 0);
    expect(snapshot.totalXp, 0);
    expect(snapshot.dailyStreak, 0);
    expect(snapshot.todayDailyScore, isNull);
  });

  test('accumulates lifetime answers, best streak and categories', () {
    final repo = ProgressRepository(box)
      ..recordGame(
        mode: GameMode.classic,
        score: 1,
        xp: 1,
        day: day1,
        correct: 7,
        answered: 10,
        bestStreak: 5,
        categoryTallies: {
          QuestionCategory.math: (correct: 4, answered: 5),
          QuestionCategory.logic: (correct: 3, answered: 5),
        },
      )
      ..recordGame(
        mode: GameMode.survival,
        score: 1,
        xp: 1,
        day: day1,
        correct: 2,
        answered: 3,
        bestStreak: 2,
        categoryTallies: {QuestionCategory.math: (correct: 2, answered: 3)},
      );
    final p = repo.snapshot(day1);
    expect(p.totalCorrect, 9);
    expect(p.totalAnswered, 13);
    expect(p.accuracy, closeTo(9 / 13, 1e-9));
    expect(p.bestStreakEver, 5, reason: 'a lower streak never replaces it');
    expect(p.tally(QuestionCategory.math), (correct: 6, answered: 8));
    expect(p.tally(QuestionCategory.logic), (correct: 3, answered: 5));
    expect(p.tally(QuestionCategory.trick), (correct: 0, answered: 0));
  });

  test('tracks dailies played and the longest daily streak', () {
    final repo = ProgressRepository(box)
      ..recordGame(mode: GameMode.daily, score: 1, xp: 1, day: day1)
      ..recordGame(mode: GameMode.daily, score: 1, xp: 1, day: day2)
      ..recordGame(mode: GameMode.daily, score: 1, xp: 1, day: day4);
    final p = repo.snapshot(day4);
    expect(p.dailiesPlayed, 3);
    expect(p.dailyStreak, 1);
    expect(p.longestDailyStreak, 2);
  });

  test('accuracy is unknown before any answer', () {
    expect(ProgressRepository(box).snapshot(day1).accuracy, isNull);
  });

  test("reset clears everything except today's daily attempt", () async {
    final repo = ProgressRepository(box)
      ..recordGame(mode: GameMode.daily, score: 400, xp: 90, day: day1)
      ..recordGame(mode: GameMode.classic, score: 900, xp: 50, day: day1);
    await repo.reset(day1);
    final p = repo.snapshot(day1);
    expect(p.totalXp, 0);
    expect(p.gamesPlayed, 0);
    expect(p.bestScore(GameMode.classic), 0);
    expect(p.dailyStreak, 0);
    expect(p.dailiesPlayed, 0);
    expect(p.todayDailyScore, 400);
    expect(box.length, 2, reason: "today's daily score and the reset epoch");
    expect(box.get(ProgressRepository.resetEpochKey), 1);
  });

  test('each reset bumps the epoch so older cloud copies lose', () async {
    final repo = ProgressRepository(box);
    await repo.reset(day1);
    await repo.reset(day1);
    expect(box.get(ProgressRepository.resetEpochKey), 2);
    expect(repo.exportRecords(day1), {ProgressRepository.resetEpochKey: 2});
  });

  test('reset on a day without a daily keeps only the epoch', () async {
    final repo = ProgressRepository(box)
      ..recordGame(mode: GameMode.daily, score: 400, xp: 90, day: day1);
    await repo.reset(day2);
    expect(box.keys, [ProgressRepository.resetEpochKey]);
  });

  group('cloud records', () {
    test('export folds the old best score and skips old dailies', () async {
      await box.putAll({
        ProgressRepository.legacyBestScoreKey: 1200,
        'daily_score_2026-09-01': 300, // long ago
        'unrelated_key': 'x',
      });
      ProgressRepository(box)
          .recordGame(mode: GameMode.daily, score: 400, xp: 90, day: day1);
      final records = ProgressRepository(box).exportRecords(day1);
      expect(records['best_score_classic'], 1200);
      expect(records.containsKey(ProgressRepository.legacyBestScoreKey), false);
      expect(records.containsKey('daily_score_2026-09-01'), false);
      expect(records.containsKey('unrelated_key'), false);
      expect(records[ProgressRepository.dailyScoreKey(day1)], 400);
      expect(records[ProgressRepository.dailyLastKey], isA<String>());
    });

    test('apply replaces the records and ignores invalid values', () async {
      final repo = ProgressRepository(box)
        ..recordGame(mode: GameMode.classic, score: 500, xp: 40, day: day1);
      await repo.applyRecords({
        'total_xp': 999,
        'best_score_survival': 700,
        'games_played': -3, // invalid
        'evil_key': 5, // unknown
      });
      expect(repo.totalXp, 999);
      expect(repo.bestScore(GameMode.survival), 700);
      expect(repo.bestScore(GameMode.classic), 0, reason: 'replaced');
      expect(repo.gamesPlayed, 0);
      expect(box.containsKey('evil_key'), isFalse);
    });

    test('export then apply round-trips', () async {
      final repo = ProgressRepository(box)
        ..recordGame(mode: GameMode.daily, score: 400, xp: 90, day: day1)
        ..recordGame(mode: GameMode.classic, score: 800, xp: 50, day: day1);
      final before = repo.snapshot(day1);
      await repo.applyRecords(repo.exportRecords(day1));
      final after = repo.snapshot(day1);
      expect(after.totalXp, before.totalXp);
      expect(after.dailyStreak, before.dailyStreak);
      expect(after.bestScore(GameMode.classic), 800);
      expect(after.todayDailyScore, 400);
    });
  });
}
