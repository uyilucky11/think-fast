import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/features/questions/application/question_engine.dart';
import 'package:think_fast/features/questions/data/question_bank_loader.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';
import 'package:think_fast/features/questions/domain/question_history.dart';

void main() {
  late QuestionBank bank;

  setUpAll(() {
    bank = QuestionBank.fromJsonSources([
      for (final path in QuestionBankLoader.assetPaths)
        File(path).readAsStringSync(),
    ]);
  });

  QuestionEngine engine({int seed = 1, QuestionHistory? history}) =>
      QuestionEngine(
        bank: bank,
        history: history ?? InMemoryQuestionHistory(),
        random: Random(seed),
      );

  test('only serves the requested categories', () {
    for (final category in QuestionCategory.values) {
      final e = engine();
      for (var i = 0; i < 200; i++) {
        final q = e.next(difficulty: Difficulty.medium, categories: {category});
        expect(q.category, category);
      }
    }
  });

  test('mixed mode serves every category', () {
    final e = engine();
    final seen = {
      for (var i = 0; i < 200; i++)
        e.next(difficulty: Difficulty.easy).category,
    };
    expect(seen, QuestionCategory.values.toSet());
  });

  test('logic mixes generated sequences and curated puzzles', () {
    final e = engine();
    final ids = [
      for (var i = 0; i < 60; i++)
        e
            .next(
              difficulty: Difficulty.medium,
              categories: {QuestionCategory.logic},
            )
            .id,
    ];
    expect(ids.any((id) => id.startsWith('seq:')), isTrue);
    expect(ids.any((id) => id.startsWith('lg_')), isTrue);
  });

  test('is deterministic for the same seed', () {
    List<String> run() {
      final e = engine(seed: 2026);
      return [
        for (var i = 0; i < 50; i++) e.next(difficulty: Difficulty.hard).prompt,
      ];
    }

    expect(run(), run());
  });

  test('never repeats a curated question within a session', () {
    final e = engine();
    final total = bank.countFor(QuestionCategory.trick);
    final ids = [
      for (var i = 0; i < total; i++)
        e
            .next(
              difficulty: Difficulty.easy,
              categories: {QuestionCategory.trick},
            )
            .id,
    ];
    expect(ids.toSet(), hasLength(total));
  });

  test('prefers the requested difficulty, then the closest one', () {
    final e = engine();
    final easyCount = bank
        .query(QuestionCategory.trick, Difficulty.easy)
        .length;
    final mediumCount = bank
        .query(QuestionCategory.trick, Difficulty.medium)
        .length;

    Difficulty draw() => e
        .next(difficulty: Difficulty.easy, categories: {QuestionCategory.trick})
        .difficulty;

    for (var i = 0; i < easyCount; i++) {
      expect(draw(), Difficulty.easy);
    }
    for (var i = 0; i < mediumCount; i++) {
      expect(draw(), Difficulty.medium);
    }
    expect(draw(), Difficulty.hard);
  });

  test('keeps working after the pool is exhausted, without back-to-back '
      'repeats', () {
    final e = engine();
    final total = bank.countFor(QuestionCategory.trick);
    String? previous;
    for (var i = 0; i < total * 3; i++) {
      final q = e.next(
        difficulty: Difficulty.medium,
        categories: {QuestionCategory.trick},
      );
      expect(q.id, isNot(previous));
      previous = q.id;
    }
  });

  test('avoids questions seen in earlier sessions', () {
    final history = InMemoryQuestionHistory();
    final e = engine(history: history);
    final easyIds = bank
        .query(QuestionCategory.knowledge, Difficulty.easy)
        .map((q) => q.id)
        .toSet();
    final half = easyIds.length ~/ 2;

    Set<String> drawEasy(int count) => {
      for (var i = 0; i < count; i++)
        e
            .next(
              difficulty: Difficulty.easy,
              categories: {QuestionCategory.knowledge},
            )
            .id,
    };

    final firstGame = drawEasy(half);
    e.startSession();
    final secondGame = drawEasy(easyIds.length - half);

    expect(firstGame.intersection(secondGame), isEmpty);
    expect(firstGame.union(secondGame), easyIds);
  });

  test('generated questions are not repeated within a session', () {
    final e = engine();
    for (final difficulty in Difficulty.values) {
      e.startSession();
      final ids = [
        for (var i = 0; i < 100; i++)
          e
              .next(difficulty: difficulty, categories: {QuestionCategory.math})
              .id,
      ];
      expect(ids.toSet(), hasLength(100), reason: difficulty.name);
    }
  });

  test('falls back to generated maths when a bank is missing', () {
    final e = QuestionEngine(
      bank: QuestionBank.empty,
      history: InMemoryQuestionHistory(),
      random: Random(3),
    );
    final trick = e.next(
      difficulty: Difficulty.easy,
      categories: {QuestionCategory.trick},
    );
    expect(trick.category, QuestionCategory.math);

    final logic = e.next(
      difficulty: Difficulty.easy,
      categories: {QuestionCategory.logic},
    );
    expect(logic.category, QuestionCategory.logic);
    expect(logic.id, startsWith('seq:'));
  });

  test('startSession resets the served counter', () {
    final e = engine();
    for (var i = 0; i < 5; i++) {
      e.next(difficulty: Difficulty.easy);
    }
    expect(e.servedThisSession, 5);
    e.startSession();
    expect(e.servedThisSession, 0);
  });

  test('rejects an empty category set', () {
    expect(
      () => engine().next(difficulty: Difficulty.easy, categories: {}),
      throwsArgumentError,
    );
  });
}
