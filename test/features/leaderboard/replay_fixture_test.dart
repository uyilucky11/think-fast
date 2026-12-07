import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/game/application/game_controller.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/leaderboard/domain/leaderboard.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/domain/daily_date.dart';
import 'package:think_fast/features/questions/application/question_providers.dart';
import 'package:think_fast/features/questions/domain/generators/math_question_generator.dart';
import 'package:think_fast/features/questions/domain/generators/sequence_question_generator.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';
import 'package:think_fast/features/shop/application/wallet_controller.dart';
import 'package:think_fast/features/shop/data/wallet_repository.dart';
import 'package:think_fast/features/shop/domain/power_up.dart';
import 'package:think_fast/features/shop/domain/wallet.dart';

import '../../helpers/test_questions.dart';
import '../../helpers/test_storage.dart';

/// Games played by the real [GameController], recorded for the server.
///
/// `functions/test/replay.test.ts` replays every game in this file and must
/// arrive at exactly the same score. That keeps the app's scoring and the
/// server's copy of it in step: change one without the other and a test
/// fails. After an intended change to scoring, rules or the question bank,
/// regenerate with:
///
///     UPDATE_FIXTURES=1 flutter test test/features/leaderboard/replay_fixture_test.dart
const String fixturePath = 'functions/test/fixtures/app_runs.json';

/// Generated questions with their right and wrong answers, so the server's
/// maths and sequence checks are tested against the real generators.
const String generatedPath = 'functions/test/fixtures/generated_questions.json';

/// Games that use every power-up, including Extra lives.
const String powerUpPath = 'functions/test/fixtures/app_powerup_runs.json';

void main() {
  late Directory dir;
  late Box<dynamic> statsBox;
  late QuestionBank bank;
  final today = DateTime(2026, 11, 20, 10);

  setUpAll(() => bank = loadTestBank());
  setUp(() async {
    dir = await initTestHive();
    statsBox = await openMemoryBox();
  });
  tearDown(() => disposeTestHive(dir));

  /// Plays one game with a random but reproducible player: mostly right,
  /// sometimes wrong, sometimes too slow, at odd microsecond timings.
  RunSubmission play(
    GameMode mode,
    int seed, {
    bool quitEarly = false,
    bool powerUps = false,
  }) {
    if (powerUps) {
      // Plenty of every power-up, on the device's copy (what the game
      // reads) and in the offline "server" wallet that spends go to.
      final plenty = Wallet(items: {for (final p in PowerUp.values) p: 100});
      unawaited(WalletCache(statsBox).writeWallet(plenty));
      unawaited(
        statsBox.put(
          LocalWalletRepository.walletKey,
          jsonEncode(plenty.toJson()),
        ),
      );
    }
    final container = ProviderContainer(
      overrides: [
        statsBoxProvider.overrideWithValue(statsBox),
        settingsBoxProvider.overrideWithValue(statsBox),
        questionBankProvider.overrideWithValue(bank),
        questionEngineProvider.overrideWithValue(testEngine(bank, seed: seed)),
        clockProvider.overrideWithValue(() => today),
        powerUpRandomProvider.overrideWithValue(Random(seed)),
      ],
    );
    addTearDown(container.dispose);
    final provider = gameControllerProvider(mode);
    container.listen(provider, (_, _) {});
    final controller = container.read(provider.notifier);
    final random = Random(seed * 31 + mode.index);
    const step = Duration(microseconds: 33331);

    void advance(Duration total) {
      var left = total;
      while (left > Duration.zero) {
        final d = left < step ? left : step;
        controller.tick(d);
        left -= d;
      }
    }

    var guard = 0;
    while (container.read(provider).phase != GamePhase.over) {
      if (++guard > 400) fail('game did not end');
      final s = container.read(provider);
      if (s.phase == GamePhase.lastChance) {
        controller.revive();
        continue;
      }
      if (s.phase == GamePhase.feedback) {
        random.nextBool()
            ? controller.continueNow()
            : advance(s.feedbackRemaining);
        continue;
      }
      if (quitEarly && s.questionNumber == 6) {
        controller.endNow();
        break;
      }
      if (powerUps) {
        final pick = random.nextDouble();
        if (pick < 0.12) {
          advance(Duration(milliseconds: 300 + random.nextInt(2000)));
          if (container.read(provider).phase != GamePhase.answering) continue;
          controller.usePowerUp(PowerUp.skip);
          continue;
        } else if (pick < 0.3) {
          controller.usePowerUp(PowerUp.freeze);
        } else if (pick < 0.45) {
          controller.usePowerUp(PowerUp.fiftyFifty);
        }
      }
      final roll = random.nextDouble();
      if (roll < 0.08) {
        // Let the clock run out (for time attack: the whole clock).
        advance(s.remaining + step);
        continue;
      }
      final maxMs = mode == GameMode.timeAttack
          ? 3500
          : s.timeLimit.inMilliseconds - 300;
      advance(
        Duration(
          microseconds: 300000 + random.nextInt(max(1, maxMs - 300) * 1000),
        ),
      );
      if (container.read(provider).phase != GamePhase.answering) continue;
      final now = container.read(provider);
      final q = now.question;
      var wrong = (q.correctIndex + 1) % q.options.length;
      while (now.hiddenOptions.contains(wrong)) {
        wrong = (wrong + 1) % q.options.length;
      }
      controller.answer(roll < 0.78 ? q.correctIndex : wrong);
    }
    final result = container.read(provider).result!;
    return RunSubmission(
      mode: mode,
      day: DailyDate.key(today),
      score: result.score,
      answers: result.answers,
      revivedAt: result.revivedAt,
    );
  }

  void matchFixture(String path, List<RunSubmission> runs) {
    final encoded =
        '${const JsonEncoder.withIndent('  ').convert([for (final run in runs) run.toJson()])}\n';
    final file = File(path);
    if (Platform.environment['UPDATE_FIXTURES'] == '1') {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(encoded);
    }
    expect(
      file.existsSync() ? file.readAsStringSync() : '<missing>',
      encoded,
      reason:
          'Scoring, rules or questions changed. If intended, regenerate the '
          'fixture (UPDATE_FIXTURES=1) and make the server tests pass.',
    );
  }

  test('recorded app games match the committed server fixture', () {
    final runs = [
      for (final mode in GameMode.values)
        for (var seed = 1; seed <= 6; seed++) play(mode, seed),
      play(GameMode.daily, 99, quitEarly: true),
    ];
    // Sanity: the fixture covers what the server must handle.
    final all = runs.expand((r) => r.answers);
    expect(all.where((a) => a.answer == null), isNotEmpty, reason: 'timeouts');
    expect(
      runs.where((r) => r.score > 0),
      hasLength(greaterThan(runs.length ~/ 2)),
    );
    matchFixture(fixturePath, runs);
  });

  test('games with power-ups match the committed server fixture', () {
    final runs = [
      for (final mode in GameMode.values)
        for (var seed = 1; seed <= 4; seed++)
          play(mode, seed + 40, powerUps: true),
    ];
    final all = runs.expand((r) => r.answers).toList();
    for (final p in PowerUp.inQuestion) {
      expect(
        all.where((a) => a.powerUps.contains(p)),
        isNotEmpty,
        reason: p.id,
      );
    }
    expect(
      runs.where(
        (r) => r.mode == GameMode.timeAttack && r.revivedAt.isNotEmpty,
      ),
      isNotEmpty,
      reason: 'a revive on the shared clock',
    );
    expect(
      runs.where(
        (r) => r.mode != GameMode.timeAttack && r.revivedAt.isNotEmpty,
      ),
      isNotEmpty,
      reason: 'a revive giving a life back',
    );
    matchFixture(powerUpPath, runs);
  });

  test('generated questions match the committed server fixture', () {
    final random = Random(2026);
    final questions = [
      for (final generator in const [
        MathQuestionGenerator(),
        SequenceQuestionGenerator(),
      ])
        for (final difficulty in Difficulty.values)
          for (var i = 0; i < 300; i++) generator.generate(difficulty, random),
    ];
    final json = [
      for (final q in questions)
        {
          'id': q.id,
          'difficulty': q.difficulty.name,
          'answer': q.correctAnswer,
          'wrong': [
            for (final (i, option) in q.options.indexed)
              if (i != q.correctIndex) option,
          ],
        },
    ];
    final encoded = '${const JsonEncoder.withIndent('  ').convert(json)}\n';
    final file = File(generatedPath);
    if (Platform.environment['UPDATE_FIXTURES'] == '1') {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(encoded);
    }
    expect(
      file.existsSync() ? file.readAsStringSync() : '<missing>',
      encoded,
      reason:
          'The question generators changed. If intended, regenerate the '
          'fixture (UPDATE_FIXTURES=1) and make the server tests pass.',
    );
  });
}
