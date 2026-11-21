import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/app/think_fast_app.dart';
import 'package:think_fast/core/audio/sound_player.dart';
import 'package:think_fast/core/constants/app_info.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/home/presentation/home_screen.dart';
import 'package:think_fast/features/onboarding/data/onboarding_repository.dart';
import 'package:think_fast/features/onboarding/presentation/onboarding_screen.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';
import 'package:think_fast/features/progress/presentation/stats_screen.dart';
import 'package:think_fast/features/questions/domain/question.dart';
import 'package:think_fast/features/settings/presentation/settings_screen.dart';

import '../helpers/recording_sound_player.dart';
import '../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> settingsBox;
  late Box<dynamic> statsBox;
  late RecordingSoundPlayer sounds;
  final today = DateTime(2026, 11, 20, 10);

  setUp(() async {
    dir = await initTestHive();
    settingsBox = await openMemoryBox();
    statsBox = await openMemoryBox();
    sounds = RecordingSoundPlayer();
  });
  tearDown(() => disposeTestHive(dir));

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
          statsBoxProvider.overrideWithValue(statsBox),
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
    await tester.pumpAndSettle();
  }

  group('onboarding', () {
    testWidgets('shows on first launch; finishing it opens home for good', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(sounds.warmUps, 1, reason: 'sounds load during the splash');
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('Think fast'), findsOneWidget);

      for (var i = 1; i < OnboardingScreen.pageCount; i++) {
        await tester.tap(find.byKey(const Key('onboarding_next')));
        await tester.pumpAndSettle();
      }
      expect(find.text("LET'S PLAY"), findsOneWidget);
      await tester.tap(find.byKey(const Key('onboarding_next')));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(settingsBox.get(OnboardingRepository.doneKey), isTrue);

      // Next launch goes straight home.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('can be skipped', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('onboarding_skip')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(settingsBox.get(OnboardingRepository.doneKey), isTrue);
    });

    testWidgets('"How to play" replays it and returns to settings', (
      tester,
    ) async {
      await settingsBox.put(OnboardingRepository.doneKey, true);
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tapVisible(tester, find.byKey(const Key('settings_how_to_play')));
      expect(find.byType(OnboardingScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('onboarding_skip')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('fits a small phone', (tester) async {
      await pumpApp(tester, size: const Size(320, 568));
      for (var i = 0; i < OnboardingScreen.pageCount; i++) {
        expect(tester.takeException(), isNull, reason: 'page ${i + 1}');
        if (i < OnboardingScreen.pageCount - 1) {
          await tester.tap(find.byKey(const Key('onboarding_next')));
          await tester.pumpAndSettle();
        }
      }
    });
  });

  group('stats and reset', () {
    void seedProgress() {
      final repo = ProgressRepository(statsBox)
        ..recordGame(
          mode: GameMode.classic,
          score: 1500,
          xp: 120,
          day: today,
          correct: 9,
          answered: 12,
          bestStreak: 6,
          categoryTallies: {
            QuestionCategory.math: (correct: 6, answered: 8),
            QuestionCategory.trick: (correct: 3, answered: 4),
          },
        )
        ..recordGame(mode: GameMode.daily, score: 700, xp: 60, day: today);
      expect(repo.gamesPlayed, 2);
    }

    testWidgets('stats screen shows lifetime numbers', (tester) async {
      await settingsBox.put(OnboardingRepository.doneKey, true);
      seedProgress();
      await pumpApp(tester);
      await tapVisible(tester, find.text('Stats'));
      expect(find.byType(StatsScreen), findsOneWidget);

      expect(find.text('Level 2'), findsOneWidget); // 180 XP
      expect(find.text('75%'), findsWidgets); // 9 of 12 overall and maths
      expect(
        tester.widget<Text>(find.byKey(const Key('stats_best_classic'))).data,
        '1500',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('stats_best_survival'))).data,
        '–',
      );
      // The category section is further down the (lazily built) list.
      await tester.scrollUntilVisible(
        find.byKey(const Key('stats_category_knowledge')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('stats_category_math'))).data,
        '75%',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('stats_category_knowledge')))
            .data,
        '–',
      );
      expect(find.text('6/8  '), findsOneWidget);
    });

    testWidgets('tapping the level bar on home opens stats', (tester) async {
      await settingsBox.put(OnboardingRepository.doneKey, true);
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home_level_bar')));
      await tester.pumpAndSettle();
      expect(find.byType(StatsScreen), findsOneWidget);
    });

    testWidgets('reset asks first, then clears progress but keeps today\'s '
        'daily attempt', (tester) async {
      await settingsBox.put(OnboardingRepository.doneKey, true);
      seedProgress();
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tapVisible(
        tester,
        find.byKey(const Key('settings_reset_progress')),
      );

      // Cancel changes nothing.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(ProgressRepository(statsBox).totalXp, 180);

      await tapVisible(
        tester,
        find.byKey(const Key('settings_reset_progress')),
      );
      await tester.tap(find.byKey(const Key('settings_reset_confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Progress reset'), findsOneWidget);

      final repo = ProgressRepository(statsBox);
      expect(repo.totalXp, 0);
      expect(repo.gamesPlayed, 0);
      expect(repo.bestScore(GameMode.classic), 0);
      expect(repo.dailyStreak(today), 0);
      expect(repo.dailyScore(today), 700, reason: 'no replaying the daily');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('0 / 100 XP'), findsOneWidget, reason: 'home refreshed');
    });

    testWidgets('stats fit a small phone', (tester) async {
      await settingsBox.put(OnboardingRepository.doneKey, true);
      seedProgress();
      await pumpApp(tester, size: const Size(320, 568));
      await tapVisible(tester, find.text('Stats'));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
