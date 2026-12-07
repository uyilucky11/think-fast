import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/account/application/account_controller.dart';
import 'package:think_fast/features/game/application/game_controller.dart';
import 'package:think_fast/features/account/application/online_services.dart';
import 'package:think_fast/features/account/domain/app_user.dart';
import 'package:think_fast/features/account/domain/auth_repository.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/game/domain/run_log.dart';
import 'package:think_fast/features/leaderboard/application/score_submitter.dart';
import 'package:think_fast/features/leaderboard/domain/leaderboard.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/application/progress_sync.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';
import 'package:think_fast/features/questions/application/question_providers.dart';

import '../helpers/fake_online.dart';
import '../helpers/test_questions.dart';
import '../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> statsBox;
  late Box<dynamic> settingsBox;
  late FakeAuthRepository auth;
  late FakeCloudProgressStore cloud;
  late FakeLeaderboardRepository leaderboard;
  var now = DateTime(2026, 11, 20, 10);

  setUp(() async {
    dir = await initTestHive();
    statsBox = await openMemoryBox();
    settingsBox = await openMemoryBox();
    auth = FakeAuthRepository();
    cloud = FakeCloudProgressStore();
    leaderboard = FakeLeaderboardRepository();
    now = DateTime(2026, 11, 20, 10);
  });
  tearDown(() => disposeTestHive(dir));

  ProviderContainer online() {
    final bank = loadTestBank();
    final container = ProviderContainer(
      overrides: [
        questionBankProvider.overrideWithValue(bank),
        questionEngineProvider.overrideWithValue(testEngine(bank)),
        statsBoxProvider.overrideWithValue(statsBox),
        settingsBoxProvider.overrideWithValue(settingsBox),
        clockProvider.overrideWithValue(() => now),
        authRepositoryProvider.overrideWithValue(auth),
        cloudProgressStoreProvider.overrideWithValue(cloud),
        leaderboardRepositoryProvider.overrideWithValue(leaderboard),
      ],
    );
    addTearDown(container.dispose);
    // As the app root does: keep the background services alive.
    container
      ..listen(progressSyncProvider, (_, _) {})
      ..listen(scoreSubmitterProvider, (_, _) {});
    return container;
  }

  /// Lets streams, listeners and fake async calls settle.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  ProgressRepository repo() => ProgressRepository(statsBox);

  GameResult result({
    GameMode mode = GameMode.classic,
    int score = 1200,
    DateTime? startedAt,
  }) => GameResult(
    mode: mode,
    score: score,
    correctCount: 3,
    answeredCount: 4,
    bestStreak: 3,
    totalAnswerTime: const Duration(seconds: 8),
    previousBest: 0,
    xpGained: 36,
    xpBefore: 0,
    answers: const [
      RunAnswer(
        questionId: 'math:2 + 3 = ?',
        answer: '5',
        elapsed: Duration(seconds: 2),
      ),
    ],
    startedAt: startedAt ?? now,
  );

  group('account', () {
    test('start-up signs in a guest; guest name matches the server', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      final user = container.read(currentUserProvider)!;
      expect(user.isAnonymous, isTrue);
      expect(
        user.publicName,
        'Guest-${user.uid.substring(0, 4).toUpperCase()}',
      );
    });

    test('no internet at start-up: error kept, game carries on', () async {
      auth.failNext = const AuthFailure('No internet connection.');
      final container = online();
      await container.read(onlineServicesProvider).start();
      expect(container.read(currentUserProvider), isNull);
      expect(
        container.read(accountControllerProvider).error,
        'No internet connection.',
      );
      // Back in the foreground with a connection: signs in.
      await container.read(onlineServicesProvider).refresh();
      await settle();
      expect(container.read(currentUserProvider), isNotNull);
      expect(container.read(accountControllerProvider).error, isNull);
    });

    test('offline builds never try to sign in', () async {
      final container = ProviderContainer(
        overrides: [
          statsBoxProvider.overrideWithValue(statsBox),
          settingsBoxProvider.overrideWithValue(settingsBox),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(onlineServicesProvider).isAvailable, isFalse);
      await container.read(onlineServicesProvider).start();
      expect(container.read(currentUserProvider), isNull);
      expect(container.read(progressSyncProvider).phase, SyncPhase.unavailable);
      expect(container.read(scoreSubmitterProvider), isNull);
    });
  });

  group('cloud sync', () {
    test('first sign-in uploads this device\'s progress', () async {
      repo().recordGame(mode: GameMode.classic, score: 800, xp: 60, day: now);
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      final uid = container.read(currentUserProvider)!.uid;
      expect(cloud.docs[uid], containsPair('best_score_classic', 800));
      expect(cloud.docs[uid], containsPair('total_xp', 60));
      expect(container.read(progressSyncProvider).phase, SyncPhase.synced);
    });

    test('progress from another device is merged in and shown', () async {
      auth = FakeAuthRepository(
        user: const AppUser(uid: 'player1', method: SignInMethod.google),
      );
      cloud.docs['player1'] = {
        'total_xp': 900,
        'games_played': 30,
        'best_score_survival': 2500,
      };
      repo().recordGame(mode: GameMode.classic, score: 800, xp: 60, day: now);
      final container = online();
      container.read(progressSyncProvider);
      await settle();

      final progress = container.read(progressControllerProvider);
      expect(progress.totalXp, 900, reason: 'larger copy wins');
      expect(progress.bestScore(GameMode.survival), 2500);
      expect(progress.bestScore(GameMode.classic), 800);
      expect(cloud.docs['player1'], containsPair('best_score_classic', 800));
    });

    test('a reset replaces the cloud copy instead of being undone', () async {
      auth = FakeAuthRepository(
        user: const AppUser(uid: 'player1', method: SignInMethod.guest),
      );
      cloud.docs['player1'] = {'total_xp': 900, 'games_played': 30};
      final container = online();
      await settle();
      expect(container.read(progressControllerProvider).totalXp, 900);

      await container.read(progressControllerProvider.notifier).reset();
      await container.read(progressSyncProvider.notifier).sync();
      expect(container.read(progressControllerProvider).totalXp, 0);
      expect(cloud.docs['player1'], {'reset_epoch': 1});
    });

    test('failures are reported in the status and retried later', () async {
      auth = FakeAuthRepository(
        user: const AppUser(uid: 'player1', method: SignInMethod.guest),
      );
      cloud.failNext = FirebaseException(plugin: 'test', code: 'unavailable');
      final container = online();
      await settle();
      final failed = container.read(progressSyncProvider);
      expect(failed.phase, SyncPhase.failed);
      expect(failed.error, 'No internet connection.');

      await container.read(progressSyncProvider.notifier).sync();
      expect(container.read(progressSyncProvider).phase, SyncPhase.synced);
    });

    test('switching account syncs the new account', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      final saves = cloud.saves;
      auth.googleOutcome = SignInOutcome.switchedAccount;
      repo().recordGame(mode: GameMode.classic, score: 500, xp: 40, day: now);
      await container
          .read(accountControllerProvider.notifier)
          .signInWithGoogle();
      await settle();
      expect(cloud.saves, greaterThan(saves));
      expect(cloud.docs['google-uid'], containsPair('best_score_classic', 500));
    });
  });

  group('score submission', () {
    test('a finished game is synced and submitted with its own log', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      final provider = gameControllerProvider(GameMode.classic);
      container.listen(provider, (_, _) {});
      final game = container.read(provider.notifier);
      while (container.read(provider).phase != GamePhase.over) {
        final s = container.read(provider);
        if (s.phase == GamePhase.feedback) {
          game.continueNow();
          continue;
        }
        if (s.phase == GamePhase.lastChance) {
          // The starter Extra life is offered; turn it down.
          game.declineRevive();
          continue;
        }
        game.tick(const Duration(milliseconds: 90));
        game.tick(const Duration(milliseconds: 90));
        game.tick(const Duration(milliseconds: 90));
        game.tick(const Duration(milliseconds: 90));
        // Two right, then wrong until the lives run out.
        game.answer(
          s.answeredCount < 2
              ? s.question.correctIndex
              : (s.question.correctIndex + 1) % s.question.options.length,
        );
      }
      await settle();
      final result = container.read(provider).result!;
      final sent = leaderboard.submitted.single;
      expect(sent.score, result.score);
      expect(sent.answers, result.answers);
      expect(sent.answers, hasLength(5));
      final uid = container.read(currentUserProvider)!.uid;
      expect(cloud.docs[uid], containsPair('games_played', 1));
    });

    test('a signed-in game is submitted and its rank shown', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      await container
          .read(scoreSubmitterProvider.notifier)
          .submitGame(result(score: 1200));
      final status = container.read(scoreSubmitterProvider)!;
      expect(status.phase, SubmissionPhase.submitted);
      expect(status.rank, 4);
      expect(leaderboard.submitted.single.boardId, 'classic');
      expect(leaderboard.submitted.single.score, 1200);
    });

    test('daily games go to that day\'s board', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      await container
          .read(scoreSubmitterProvider.notifier)
          .submitGame(result(mode: GameMode.daily));
      expect(leaderboard.submitted.single.boardId, 'daily-2026-11-20');
    });

    test('scores of 0 are not submitted', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await container
          .read(scoreSubmitterProvider.notifier)
          .submitGame(result(score: 0));
      expect(leaderboard.submitted, isEmpty);
      expect(container.read(scoreSubmitterProvider), isNull);
    });

    test('offline: queued (best per board), sent once back online', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      leaderboard.failures.addAll([
        const LeaderboardFailure('offline', retryable: true),
        const LeaderboardFailure('offline', retryable: true),
        const LeaderboardFailure('offline', retryable: true),
      ]);
      final submitter = container.read(scoreSubmitterProvider.notifier);
      await submitter.submitGame(result(score: 900));
      expect(
        container.read(scoreSubmitterProvider)!.phase,
        SubmissionPhase.queued,
      );
      await submitter.submitGame(result(score: 1500));
      await submitter.submitGame(result(mode: GameMode.survival, score: 300));
      final queued = PendingRunStore(settingsBox).read();
      expect(queued.map((r) => (r.boardId, r.score)), [
        ('classic', 1500),
        ('survival', 300),
      ]);

      await container.read(onlineServicesProvider).refresh();
      expect(leaderboard.submitted.map((r) => r.score), [1500, 300]);
      expect(PendingRunStore(settingsBox).read(), isEmpty);
    });

    test('signed out: queued, then sent automatically on sign-in', () async {
      auth.failNext = const AuthFailure('No internet connection.');
      final container = online();
      await container.read(onlineServicesProvider).start();
      await container
          .read(scoreSubmitterProvider.notifier)
          .submitGame(result());
      expect(PendingRunStore(settingsBox).read(), hasLength(1));

      await container.read(onlineServicesProvider).start();
      await settle();
      expect(leaderboard.submitted, hasLength(1));
      expect(PendingRunStore(settingsBox).read(), isEmpty);
    });

    test('a refused score is shown and dropped, not retried', () async {
      final container = online();
      await container.read(onlineServicesProvider).start();
      await settle();
      leaderboard.failures.add(
        const LeaderboardFailure('could not be verified', retryable: false),
      );
      await container
          .read(scoreSubmitterProvider.notifier)
          .submitGame(result());
      final status = container.read(scoreSubmitterProvider)!;
      expect(status.phase, SubmissionPhase.rejected);
      expect(status.message, 'could not be verified');
      expect(PendingRunStore(settingsBox).read(), isEmpty);
    });

    test(
      'stale queued dailies are dropped (the server would refuse them)',
      () async {
        final store = PendingRunStore(settingsBox);
        await store.add(
          RunSubmission.fromJson({
            ...result(mode: GameMode.daily).let(_toRun).toJson(),
            'day': '2026-11-17',
          }),
          now,
        );
        await store.add(result(mode: GameMode.daily).let(_toRun), now);
        expect(store.read().map((r) => r.day), ['2026-11-20']);
      },
    );

    test('a corrupt queue is reported and reset, not fatal', () async {
      await settingsBox.put(PendingRunStore.key, 'not json');
      expect(PendingRunStore(settingsBox).read(), isEmpty);
    });
  });
}

RunSubmission _toRun(GameResult r) => RunSubmission(
  mode: r.mode,
  day: '2026-11-20',
  score: r.score,
  answers: r.answers,
);

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
