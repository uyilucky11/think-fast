import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/app/router.dart';
import 'package:think_fast/app/think_fast_app.dart';
import 'package:think_fast/core/audio/sound_player.dart';
import 'package:think_fast/core/constants/app_info.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/account/application/account_controller.dart';
import 'package:think_fast/features/account/domain/auth_repository.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/game/domain/run_log.dart';
import 'package:think_fast/features/leaderboard/application/score_submitter.dart';
import 'package:think_fast/features/leaderboard/domain/leaderboard.dart';
import 'package:think_fast/features/leaderboard/presentation/leaderboard_screen.dart';
import 'package:think_fast/features/onboarding/data/onboarding_repository.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/application/progress_sync.dart';

import '../helpers/fake_online.dart';
import '../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> settingsBox;
  late Box<dynamic> statsBox;
  late FakeAuthRepository auth;
  late FakeCloudProgressStore cloud;
  late FakeLeaderboardRepository leaderboard;
  final today = DateTime(2026, 11, 20, 10);
  const guestUid = 'guest1xyz'; // the fake's first guest

  setUp(() async {
    dir = await initTestHive();
    settingsBox = await openMemoryBox();
    statsBox = await openMemoryBox();
    await settingsBox.put(OnboardingRepository.doneKey, true);
    auth = FakeAuthRepository();
    cloud = FakeCloudProgressStore();
    leaderboard = FakeLeaderboardRepository();
  });
  tearDown(() => disposeTestHive(dir));

  Future<void> pumpApp(
    WidgetTester tester, {
    bool online = true,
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
          soundPlayerProvider.overrideWithValue(const SilentSoundPlayer()),
          if (online) ...[
            authRepositoryProvider.overrideWithValue(auth),
            cloudProgressStoreProvider.overrideWithValue(cloud),
            leaderboardRepositoryProvider.overrideWithValue(leaderboard),
          ],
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

  LeaderboardEntry entry(String uid, String name, int score, int rank) =>
      LeaderboardEntry(uid: uid, name: name, score: score, rank: rank);

  group('offline build', () {
    testWidgets('leaderboard and account explain they are offline', (
      tester,
    ) async {
      await pumpApp(tester, online: false);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      expect(find.byKey(const Key('leaderboard_unavailable')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tapVisible(tester, find.text('Settings'));
      expect(find.byKey(const Key('settings_account_offline')), findsOneWidget);
    });
  });

  group('leaderboard screen', () {
    testWidgets('lists the top scores and highlights the player', (
      tester,
    ) async {
      leaderboard.boards['classic'] = [
        entry('u1', 'Zed', 5000, 1),
        entry(guestUid, 'Guest-GUES', 3000, 2),
        entry('u3', 'Mo', 1200, 3),
      ];
      await pumpApp(tester);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );

      expect(find.byType(LeaderboardScreen), findsOneWidget);
      expect(find.text('Zed'), findsOneWidget);
      expect(find.text('5000'), findsOneWidget);
      expect(find.text('Guest-GUES (you)'), findsOneWidget);
      expect(find.byKey(const Key('leaderboard_row_mine')), findsOneWidget);
      expect(find.byKey(const Key('leaderboard_my_rank')), findsNothing);
      expect(leaderboard.loaded, contains('classic'));
    });

    testWidgets("the Today tab shows today's daily board", (tester) async {
      await pumpApp(tester);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      // The tab bar scrolls on narrow phones.
      await tapVisible(tester, find.byKey(const Key('leaderboard_tab_daily')));
      expect(leaderboard.loaded, contains('daily-2026-11-20'));
      expect(find.byKey(const Key('leaderboard_empty')), findsOneWidget);
      expect(find.text("Be the first on today's board!"), findsOneWidget);
    });

    testWidgets('a rank outside the top list is pinned at the bottom', (
      tester,
    ) async {
      leaderboard.boards['classic'] = [
        for (var i = 1; i <= 50; i++) entry('u$i', 'P$i', 10000 - i, i),
        entry(guestUid, 'Guest-GUES', 40, 57),
      ];
      await pumpApp(tester);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      final pinned = find.byKey(const Key('leaderboard_my_rank'));
      expect(pinned, findsOneWidget);
      expect(
        find.descendant(of: pinned, matching: find.text('#57')),
        findsOneWidget,
      );
    });

    testWidgets('a load error offers a retry', (tester) async {
      leaderboard.loadError = StateError('offline');
      await pumpApp(tester);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      expect(find.byKey(const Key('leaderboard_error')), findsOneWidget);

      leaderboard
        ..loadError = null
        ..boards['classic'] = [entry('u1', 'Zed', 5000, 1)];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Zed'), findsOneWidget);
    });

    testWidgets('not connected: explains and can try again', (tester) async {
      auth.failNext = const AuthFailure('No internet connection.');
      await pumpApp(tester);
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      expect(find.byKey(const Key('leaderboard_signed_out')), findsOneWidget);
      expect(find.text('No internet connection.'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('leaderboard_tab_classic')), findsOneWidget);
    });

    testWidgets('fits a small phone', (tester) async {
      leaderboard.boards['classic'] = [
        entry('u1', 'A very long player name that goes on', 123456, 1),
        entry(guestUid, 'Guest-GUES', 3000, 2),
      ];
      await pumpApp(tester, size: const Size(320, 568));
      await tapVisible(
        tester,
        find.byKey(const Key('home_leaderboard_button')),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('account in settings', () {
    testWidgets('guest signs in with Google, keeps progress, signs out', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      expect(find.byKey(const Key('settings_account_guest')), findsOneWidget);
      expect(find.text('Guest player (Guest-GUES)'), findsOneWidget);
      expect(find.text('Cloud save: up to date'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings_google_sign_in')));
      await tester.pumpAndSettle();
      expect(find.text('Signed in. Your progress is kept.'), findsOneWidget);
      expect(find.byKey(const Key('settings_account_google')), findsOneWidget);
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('ada@example.com · Google'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings_sign_out')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings_account_guest')), findsOneWidget);
    });

    testWidgets('switching to an existing account says progress merged', (
      tester,
    ) async {
      auth.googleOutcome = SignInOutcome.switchedAccount;
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tester.tap(find.byKey(const Key('settings_google_sign_in')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Signed in. Progress on this device was merged into your account.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('no Apple button on Android or the web', (tester) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      expect(find.byKey(const Key('settings_apple_sign_in')), findsNothing);
    });

    testWidgets('iPhone: Sign in with Apple comes first and keeps progress', (
      tester,
    ) async {
      auth.apple = true;
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      final apple = find.byKey(const Key('settings_apple_sign_in'));
      final google = find.byKey(const Key('settings_google_sign_in'));
      expect(apple, findsOneWidget);
      expect(
        tester.getTopLeft(apple).dy,
        lessThan(tester.getTopLeft(google).dy),
      );

      await tester.tap(apple);
      await tester.pumpAndSettle();
      expect(find.text('Signed in. Your progress is kept.'), findsOneWidget);
      expect(find.byKey(const Key('settings_account_apple')), findsOneWidget);
      // Apple accounts that hide their name get a neutral tag.
      expect(find.text('Player-GUES'), findsOneWidget);
      expect(find.text('Signed in with Apple'), findsOneWidget);
    });

    testWidgets('delete account asks first, then starts a new guest', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tester.tap(find.byKey(const Key('settings_google_sign_in')));
      await tester.pumpAndSettle();

      await tapVisible(
        tester,
        find.byKey(const Key('settings_delete_account')),
      );
      expect(find.text('Delete your account?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(auth.deleted, isEmpty);

      await tapVisible(
        tester,
        find.byKey(const Key('settings_delete_account')),
      );
      await tester.tap(
        find.byKey(const Key('settings_delete_account_confirm')),
      );
      await tester.pumpAndSettle();
      expect(auth.deleted, [guestUid]);
      expect(find.text('Account deleted'), findsOneWidget);
      expect(find.byKey(const Key('settings_account_guest')), findsOneWidget);
    });

    testWidgets('a failed deletion says so and keeps the account', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      auth.failNext = const AuthFailure(
        'No internet connection. Your account was not deleted.',
      );
      await tapVisible(
        tester,
        find.byKey(const Key('settings_delete_account')),
      );
      await tester.tap(
        find.byKey(const Key('settings_delete_account_confirm')),
      );
      await tester.pumpAndSettle();
      expect(auth.deleted, isEmpty);
      expect(
        find.text('No internet connection. Your account was not deleted.'),
        findsOneWidget,
      );
    });

    testWidgets('a cancelled sign-in changes nothing', (tester) async {
      auth.googleOutcome = SignInOutcome.cancelled;
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tester.tap(find.byKey(const Key('settings_google_sign_in')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('settings_account_guest')), findsOneWidget);
      expect(find.byKey(const Key('settings_account_error')), findsNothing);
    });

    testWidgets('a failed sign-in shows why', (tester) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      auth.failNext = const AuthFailure('Google sign-in failed.');
      await tester.tap(find.byKey(const Key('settings_google_sign_in')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('settings_account_error')))
            .data,
        'Google sign-in failed.',
      );
    });

    testWidgets('the reset warning mentions the cloud save when signed in', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tapVisible(
        tester,
        find.byKey(const Key('settings_reset_progress')),
      );
      expect(
        find.textContaining('on this device and in your cloud save'),
        findsOneWidget,
      );
    });
  });

  group('results screen', () {
    Future<void> showResult(WidgetTester tester, GameResult result) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThinkFastApp)),
      );
      await container.read(scoreSubmitterProvider.notifier).submitGame(result);
      container.read(routerProvider).go(AppRoutes.results, extra: result);
      await tester.pumpAndSettle();
    }

    final result = GameResult(
      mode: GameMode.classic,
      score: 1200,
      correctCount: 3,
      answeredCount: 4,
      bestStreak: 3,
      totalAnswerTime: const Duration(seconds: 8),
      previousBest: 2000,
      xpGained: 36,
      xpBefore: 0,
      answers: const [
        RunAnswer(
          questionId: 'math:2 + 3 = ?',
          answer: '5',
          elapsed: Duration(seconds: 2),
        ),
      ],
      startedAt: today,
    );

    testWidgets('shows the leaderboard rank', (tester) async {
      leaderboard.rank = 12;
      await pumpApp(tester);
      await showResult(tester, result);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('results_leaderboard_status')))
            .data,
        'Leaderboard rank #12',
      );
    });

    testWidgets('says the score is saved for later when offline', (
      tester,
    ) async {
      leaderboard.failures.add(
        const LeaderboardFailure('offline', retryable: true),
      );
      await pumpApp(tester);
      await showResult(tester, result);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('results_leaderboard_status')))
            .data,
        "Saved. It will reach the leaderboard when you're online.",
      );
    });

    testWidgets('shows nothing in an offline build', (tester) async {
      await pumpApp(tester, online: false);
      await showResult(tester, result);
      expect(find.byKey(const Key('results_leaderboard_status')), findsNothing);
    });
  });
}
