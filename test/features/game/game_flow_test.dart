import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/app/think_fast_app.dart';
import 'package:think_fast/core/constants/app_info.dart';
import 'package:think_fast/core/audio/game_sound.dart';
import 'package:think_fast/core/audio/sound_player.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/core/theme/app_colors.dart';
import 'package:think_fast/features/game/application/game_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:think_fast/app/router.dart';
import 'package:think_fast/core/widgets/balloon_burst.dart';
import 'package:think_fast/core/widgets/confetti_burst.dart';
import 'package:think_fast/core/widgets/game_button.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_rules.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/game/presentation/game_screen.dart';
import 'package:think_fast/features/game/presentation/results_screen.dart';
import 'package:think_fast/features/game/presentation/mode_select_screen.dart';
import 'package:think_fast/features/home/presentation/home_screen.dart';
import 'package:think_fast/features/onboarding/data/onboarding_repository.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';
import 'package:think_fast/features/questions/application/question_providers.dart';
import 'package:think_fast/features/questions/domain/question_bank.dart';

import '../../helpers/recording_sound_player.dart';
import '../../helpers/test_questions.dart';
import '../../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> settingsBox;
  late Box<dynamic> historyBox;
  late Box<dynamic> statsBox;
  late QuestionBank bank;
  late RecordingSoundPlayer sounds;

  setUpAll(() => bank = loadTestBank());

  setUp(() async {
    dir = await initTestHive();
    settingsBox = await openMemoryBox();
    historyBox = await openMemoryBox();
    statsBox = await openMemoryBox();
    sounds = RecordingSoundPlayer();
    await settingsBox.put(OnboardingRepository.doneKey, true);
  });
  tearDown(() => disposeTestHive(dir));

  final today = DateTime(2026, 11, 20, 10);
  final classicLives = GameRules.classic.maxLives!;
  ProgressRepository progress() => ProgressRepository(statsBox);

  /// The game screen runs a frame ticker, so `pumpAndSettle` never settles.
  /// Pump in small steps instead (the controller clamps long ticks).
  Future<void> pumpFor(WidgetTester tester, Duration total) async {
    const step = Duration(milliseconds: 50);
    var left = total;
    while (left > Duration.zero) {
      final d = left < step ? left : step;
      await tester.pump(d);
      left -= d;
    }
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(400, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsBoxProvider.overrideWithValue(settingsBox),
          questionHistoryBoxProvider.overrideWithValue(historyBox),
          statsBoxProvider.overrideWithValue(statsBox),
          questionBankProvider.overrideWithValue(bank),
          questionEngineProvider.overrideWithValue(testEngine(bank)),
          clockProvider.overrideWithValue(() => today),
          soundPlayerProvider.overrideWithValue(sounds),
        ],
        child: const ThinkFastApp(),
      ),
    );
    await tester.pump(AppInfo.splashDuration);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  /// Closes the "Wanna try again?" mascot on the results screen, waiting
  /// for it to pop up first, so the buttons underneath can be tapped.
  Future<void> closeTryAgain(WidgetTester tester) async {
    await pumpFor(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('try_again_popup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('try_again_no')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('try_again_popup')), findsNothing);
  }

  /// Opens the app and starts [mode] the way a player would.
  Future<void> startGame(
    WidgetTester tester, {
    GameMode mode = GameMode.classic,
    Size size = const Size(400, 800),
  }) async {
    await pumpApp(tester, size: size);
    if (mode == GameMode.daily) {
      await tapVisible(tester, find.byKey(const Key('home_daily_button')));
    } else {
      await tapVisible(tester, find.text('PLAY'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(Key('mode_card_${mode.name}')));
    }
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(find.byType(GameScreen), findsOneWidget);
    await pumpFor(tester, GameScreen.introDuration);
  }

  GameState gameState(WidgetTester tester) {
    final screen = find.byType(GameScreen);
    return ProviderScope.containerOf(tester.element(screen))
        .read(gameControllerProvider(tester.widget<GameScreen>(screen).mode));
  }

  Future<void> tapOption(WidgetTester tester, int index) async {
    await tester.tap(find.byKey(Key('answer_option_$index')));
    await tester.pump();
  }

  int wrongIndex(GameState s) => s.question.correctIndex == 0 ? 1 : 0;

  Future<void> finishByMissing(WidgetTester tester, int misses) async {
    for (var i = 0; i < misses; i++) {
      await tapOption(tester, wrongIndex(gameState(tester)));
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('play a question correctly, then move to the next one', (
    tester,
  ) async {
    await startGame(tester);

    final s = gameState(tester);
    expect(find.text('Q1'), findsOneWidget);
    expect(find.text(s.question.prompt), findsOneWidget);
    for (var i = 0; i < s.question.options.length; i++) {
      expect(find.byKey(Key('answer_option_$i')), findsOneWidget);
    }
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));

    await tapOption(tester, s.question.correctIndex);
    final after = gameState(tester);
    expect(after.lastOutcome, AnswerOutcome.correct);
    expect(find.text('+${after.lastPoints}'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    await pumpFor(tester, GameRules.classic.correctFeedback);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('${after.score}'), findsOneWidget);
  });

  testWidgets('the next question never inherits the last answer colours', (
    tester,
  ) async {
    await startGame(tester);
    final correct = gameState(tester).question.correctIndex;
    await tapOption(tester, correct);
    await pumpFor(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('game_continue')));
    // A single frame later every option must already look idle.
    await tester.pump(const Duration(milliseconds: 16));

    for (var i = 0; i < gameState(tester).question.options.length; i++) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(Key('answer_option_$i')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (box.decoration as BoxDecoration).color,
        AppColors.surface,
        reason: 'option $i',
      );
    }
  });

  testWidgets('the countdown runs out and costs a life', (tester) async {
    await startGame(tester);
    final limit = gameState(tester).timeLimit;

    await pumpFor(tester, limit ~/ 2);
    final seconds = tester.widget<Text>(
      find.byKey(const Key('game_timer_seconds')),
    );
    expect(seconds.data, '${(limit ~/ 2).inSeconds}');

    await pumpFor(tester, limit ~/ 2 + const Duration(milliseconds: 100));
    expect(find.text("Time's up!"), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
  });

  testWidgets('tapping the card skips the feedback', (tester) async {
    await startGame(tester);
    await tapOption(tester, wrongIndex(gameState(tester)));
    expect(find.text('Wrong!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('game_continue')));
    await tester.pump();
    expect(gameState(tester).questionNumber, 2);
    expect(gameState(tester).phase, GamePhase.answering);
  });

  testWidgets('pause freezes the game; resume and quit work', (tester) async {
    await startGame(tester);
    await tester.tap(find.byKey(const Key('game_pause_button')));
    await tester.pump();
    expect(find.byKey(const Key('game_pause_overlay')), findsOneWidget);

    final remaining = gameState(tester).remaining;
    await pumpFor(tester, const Duration(seconds: 3));
    expect(gameState(tester).remaining, remaining);

    await tester.tap(find.text('Resume'));
    await tester.pump();
    expect(find.byKey(const Key('game_pause_overlay')), findsNothing);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(gameState(tester).remaining, lessThan(remaining));

    await tester.tap(find.byKey(const Key('game_pause_button')));
    await tester.pump();
    await tester.tap(find.text('Quit game'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(progress().gamesPlayed, 0);
  });

  testWidgets('system back pauses instead of leaving', (tester) async {
    await startGame(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('game_pause_overlay')), findsOneWidget);
    expect(find.byType(GameScreen), findsOneWidget);
  });

  testWidgets('losing all lives shows results; play again starts fresh', (
    tester,
  ) async {
    await startGame(tester);
    await tapOption(tester, gameState(tester).question.correctIndex);
    final score = gameState(tester).score;
    await tester.tap(find.byKey(const Key('game_continue')));
    await tester.pump();

    for (var i = 0; i < classicLives; i++) {
      await tapOption(tester, wrongIndex(gameState(tester)));
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.byType(ResultsScreen), findsOneWidget);
    expect(find.text('GAME OVER'), findsOneWidget);
    expect(find.byKey(const Key('results_new_best')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('results_score'))).data,
      '$score',
    );
    expect(find.text('Best: $score'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(progress().bestScore(GameMode.classic), score);
    expect(find.text('CLASSIC'), findsOneWidget);
    expect(find.text('+12 XP'), findsOneWidget);
    expect(find.byKey(const Key('results_daily_streak')), findsNothing);

    await closeTryAgain(tester);
    await tapVisible(tester, find.text('PLAY AGAIN'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    await pumpFor(tester, GameScreen.introDuration);
    final fresh = gameState(tester);
    expect(fresh.questionNumber, 1);
    expect(fresh.lives, classicLives);
    expect(fresh.score, 0);

    // Lose straight away: score 0 is not a new best.
    for (var i = 0; i < classicLives; i++) {
      await tapOption(tester, wrongIndex(gameState(tester)));
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('results_new_best')), findsNothing);
    expect(find.text('Best: $score'), findsOneWidget);

    await tapVisible(tester, find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('no overflow on a small phone across many questions', (
    tester,
  ) async {
    await startGame(tester, size: const Size(320, 568));
    // Answer 30 correctly (all difficulties, every category), then miss to
    // show the longer feedback with explanations.
    for (var i = 0; i < 30; i++) {
      await tapOption(tester, gameState(tester).question.correctIndex);
      expect(tester.takeException(), isNull, reason: 'question ${i + 1}');
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
    for (var i = 0; i < classicLives - 1; i++) {
      await tapOption(tester, wrongIndex(gameState(tester)));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump(const Duration(milliseconds: 300));
    }
  });

  testWidgets('results route without a game offers a way home', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ResultsScreen(result: null)),
    );
    expect(find.text('No game to show'), findsOneWidget);
  });

  testWidgets('PLAY opens the mode list with best scores', (tester) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('PLAY'));
    await tester.pumpAndSettle();
    expect(find.byType(ModeSelectScreen), findsOneWidget);
    for (final mode in GameMode.freePlay) {
      expect(find.text(mode.label), findsOneWidget);
    }
    expect(find.text('Not played yet'), findsNWidgets(3));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('time attack has no hearts and shows time gained or lost', (
    tester,
  ) async {
    await startGame(tester, mode: GameMode.timeAttack);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    expect(find.text('60'), findsOneWidget);

    final before = gameState(tester).remaining;
    await tapOption(tester, wrongIndex(gameState(tester)));
    expect(find.text('−3s'), findsOneWidget);
    expect(gameState(tester).remaining, before - const Duration(seconds: 3));
  });

  testWidgets('survival shows a single heart', (tester) async {
    await startGame(tester, mode: GameMode.survival);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    await finishByMissing(tester, 1);
    expect(find.byType(ResultsScreen), findsOneWidget);
    expect(find.text('SURVIVAL'), findsOneWidget);
    expect(find.text('PLAY AGAIN'), findsOneWidget);
  });

  testWidgets('daily challenge: one attempt, then locked until tomorrow', (
    tester,
  ) async {
    await startGame(tester, mode: GameMode.daily);
    expect(find.text('Q1/15'), findsOneWidget);

    await tapOption(tester, gameState(tester).question.correctIndex);
    final score = gameState(tester).score;
    await tester.tap(find.byKey(const Key('game_pause_button')));
    await tester.pump();
    expect(find.textContaining('one attempt per day'), findsOneWidget);
    await tester.tap(find.text('End challenge'));
    await tester.pumpAndSettle();

    // Quitting the daily ends it: results, no replay.
    expect(find.byType(ResultsScreen), findsOneWidget);
    expect(find.text('CHALLENGE DONE'), findsOneWidget);
    expect(find.text('PLAY AGAIN'), findsNothing);
    expect(find.byKey(const Key('results_daily_streak')), findsOneWidget);
    expect(progress().dailyScore(today), score);
    await pumpFor(tester, const Duration(seconds: 3));
    expect(
      find.byKey(const Key('try_again_popup')),
      findsNothing,
      reason: 'the daily challenge has no second try',
    );

    await tapVisible(tester, find.text('Home'));
    await tester.pumpAndSettle();
    final daily = tester.widget<GameButton>(
      find.byKey(const Key('home_daily_button')),
    );
    expect(daily.onPressed, isNull);
    expect(daily.badge, 'DONE');
    expect(find.textContaining("Today's score: $score"), findsOneWidget);

    // Even a direct link cannot start a second attempt.
    GoRouter.of(tester.element(find.byType(HomeScreen)))
        .go(AppRoutes.game(GameMode.daily));
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a happy emoji for a right answer, a sad one for a miss', (
    tester,
  ) async {
    const happy = ['😄', '🤩', '😎', '🥳', '😁'];
    const sad = ['😢', '😞', '😭', '😟', '🙁'];
    String emoji() =>
        tester.widget<Text>(find.byKey(const Key('game_feedback_emoji'))).data!;

    await startGame(tester);
    expect(find.byKey(const Key('game_feedback_emoji')), findsNothing);

    await tapOption(tester, gameState(tester).question.correctIndex);
    expect(happy, contains(emoji()));
    await tester.tap(find.byKey(const Key('game_continue')));
    await tester.pump();

    await tapOption(tester, wrongIndex(gameState(tester)));
    expect(sad, contains(emoji()));
    await tester.tap(find.byKey(const Key('game_continue')));
    await tester.pump();

    await pumpFor(tester, gameState(tester).timeLimit);
    expect(sad, contains(emoji()), reason: "time's up is a miss too");
  });

  testWidgets('the mascot asks "Wanna try again?" and starts a new game', (
    tester,
  ) async {
    await startGame(tester);
    await finishByMissing(tester, classicLives);
    expect(find.byType(ResultsScreen), findsOneWidget);
    expect(find.byKey(const Key('try_again_popup')), findsNothing);

    await pumpFor(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Wanna try again?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('try_again_yes')));
    await pumpFor(tester, const Duration(milliseconds: 400));
    await pumpFor(tester, GameScreen.introDuration);
    expect(find.byType(GameScreen), findsOneWidget);
    final fresh = gameState(tester);
    expect(fresh.questionNumber, 1);
    expect(fresh.lives, classicLives);
  });

  testWidgets('tapping outside the mascot closes it', (tester) async {
    await startGame(tester);
    await finishByMissing(tester, classicLives);
    await pumpFor(tester, const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('try_again_popup')), findsNothing);
    expect(find.byType(ResultsScreen), findsOneWidget);
  });

  testWidgets('home level bar picks up XP from a finished game', (
    tester,
  ) async {
    await startGame(tester);
    for (var i = 0; i < 5; i++) {
      await tapOption(tester, gameState(tester).question.correctIndex);
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
    }
    await finishByMissing(tester, classicLives);
    // 5 correct x10 + best streak 5 x2.
    expect(find.text('+60 XP'), findsOneWidget);
    await closeTryAgain(tester);
    await tapVisible(tester, find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('60 / 100 XP'), findsOneWidget);
    expect(find.text('Level 1'), findsOneWidget);
  });

  testWidgets('menus fit a small phone', (tester) async {
    await pumpApp(tester, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    await tapVisible(tester, find.text('PLAY'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('countdown, sound and celebration', () {
    Future<void> openClassic(WidgetTester tester) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('PLAY'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('mode_card_classic')));
      await pumpFor(tester, const Duration(milliseconds: 400));
    }

    testWidgets('3-2-1-GO hides the question and blocks answers', (
      tester,
    ) async {
      await openClassic(tester);
      expect(find.text('3'), findsOneWidget);
      final s = gameState(tester);
      expect(find.text(s.question.prompt), findsNothing);
      for (final option in s.question.options) {
        expect(find.text(option), findsNothing);
      }
      await tester.tap(find.byKey(const Key('answer_option_0')));
      await tester.pump();
      expect(gameState(tester).answeredCount, 0);
      expect(
        gameState(tester).remaining,
        gameState(tester).timeLimit,
        reason: 'the game clock waits for the countdown',
      );

      await pumpFor(tester, GameScreen.introStep * 3);
      expect(find.text('GO!'), findsOneWidget);
      await pumpFor(tester, GameScreen.introGo);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(s.question.prompt), findsOneWidget);
      expect(
        sounds.played.where((x) => x == GameSound.countdown),
        hasLength(3),
      );
      expect(sounds.played.where((x) => x == GameSound.go), hasLength(1));
    });

    testWidgets('pausing during the countdown holds it', (tester) async {
      await openClassic(tester);
      await tester.tap(find.byKey(const Key('game_pause_button')));
      await tester.pump();
      await pumpFor(tester, const Duration(seconds: 5));
      await tester.tap(find.text('Resume'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('GO!'), findsNothing);
      expect(gameState(tester).remaining, gameState(tester).timeLimit);
    });

    testWidgets('answers, combos and the last seconds have sounds', (
      tester,
    ) async {
      await startGame(tester);
      sounds.played.clear();
      for (var i = 0; i < 3; i++) {
        await tapOption(tester, gameState(tester).question.correctIndex);
        await tester.tap(find.byKey(const Key('game_continue')));
        await tester.pump();
      }
      expect(sounds.played, [
        GameSound.correct,
        GameSound.correct,
        GameSound.combo,
      ]);

      sounds.played.clear();
      await pumpFor(tester, gameState(tester).timeLimit);
      expect(sounds.played, [
        GameSound.tick,
        GameSound.tick,
        GameSound.tick,
        GameSound.wrong,
      ], reason: 'ticks at 3, 2, 1 seconds, then the timeout');
    });

    testWidgets('a new best celebrates; a poor game does not', (tester) async {
      await startGame(tester);
      await tapOption(tester, gameState(tester).question.correctIndex);
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
      await finishByMissing(tester, classicLives);
      expect(sounds.played.last, GameSound.celebrate);
      expect(find.byType(ConfettiBurst), findsOneWidget);
      expect(find.byType(BalloonBurst), findsOneWidget);

      await closeTryAgain(tester);
      await tapVisible(tester, find.text('PLAY AGAIN'));
      await pumpFor(tester, const Duration(milliseconds: 400));
      await pumpFor(tester, GameScreen.introDuration);
      await finishByMissing(tester, classicLives);
      expect(sounds.played.last, GameSound.gameOver);
      expect(find.byType(ConfettiBurst), findsNothing);
      expect(find.byType(BalloonBurst), findsNothing);
    });

    testWidgets('no sound at all when sound is switched off', (tester) async {
      await settingsBox.put('sound_enabled', false);
      await startGame(tester);
      await tapOption(tester, gameState(tester).question.correctIndex);
      await tester.tap(find.byKey(const Key('game_continue')));
      await tester.pump();
      await finishByMissing(tester, classicLives);
      expect(sounds.played, isEmpty);
    });
  });

  testWidgets('confetti is skipped when the system reduces motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ConfettiBurst(),
        ),
      ),
    );
    expect(find.byKey(const Key('confetti_burst')), findsNothing);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ConfettiBurst(),
        ),
      ),
    );
    expect(find.byKey(const Key('confetti_burst')), findsOneWidget);
    await tester.pump(ConfettiBurst.duration);
  });

  testWidgets('balloons are skipped when the system reduces motion', (
    tester,
  ) async {
    Widget balloons({required bool reduceMotion}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: BalloonBurst(),
      ),
    );
    await tester.pumpWidget(balloons(reduceMotion: true));
    expect(find.byKey(const Key('balloon_burst')), findsNothing);

    await tester.pumpWidget(balloons(reduceMotion: false));
    expect(find.byKey(const Key('balloon_burst')), findsOneWidget);
    // Paint every phase, pops included, without errors.
    for (var ms = 0; ms <= BalloonBurst.duration.inMilliseconds; ms += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  });
}
