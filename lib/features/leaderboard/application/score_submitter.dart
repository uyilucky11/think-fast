import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/storage/local_storage.dart';
import '../../account/application/account_controller.dart';
import '../../game/domain/game_mode.dart';
import '../../game/domain/game_state.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/domain/daily_date.dart';
import '../../shop/application/wallet_controller.dart';
import '../data/leaderboard_repository.dart';
import '../domain/leaderboard.dart';

/// Null when this build is offline (no leaderboards).
final leaderboardRepositoryProvider = Provider<LeaderboardRepository?>((ref) {
  if (!ref.watch(firebaseReadyProvider)) return null;
  return FirebaseLeaderboardRepository(
    firestore: FirebaseFirestore.instance,
    functions: FirebaseFunctions.instanceFor(region: functionsRegion),
  );
});

enum SubmissionPhase {
  /// Being sent now.
  sending,

  /// On the leaderboard.
  submitted,

  /// Saved on the device; sent when the player is back online.
  queued,

  /// The server refused it.
  rejected,
}

/// What happened to the most recent game's score.
class SubmissionStatus {
  const SubmissionStatus(this.phase, {this.rank, this.best, this.message});

  final SubmissionPhase phase;
  final int? rank;
  final int? best;
  final String? message;
}

/// Runs saved on the device until they can be submitted.
class PendingRunStore {
  PendingRunStore(this._box);

  static const String key = 'leaderboard_pending_runs';

  /// More than enough: only the best run per board is kept.
  static const int maxRuns = 10;

  final Box<dynamic> _box;

  List<RunSubmission> read() {
    final raw = _box.get(key);
    if (raw is! String) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in list)
          RunSubmission.fromJson((item as Map).cast<String, Object?>()),
      ];
    } on Object catch (error, stack) {
      // A corrupt queue must not break the game; report it and start over.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'leaderboard queue',
          silent: true,
        ),
      );
      return [];
    }
  }

  Future<void> write(List<RunSubmission> runs) => runs.isEmpty
      ? _box.delete(key)
      : _box.put(key, jsonEncode([for (final run in runs) run.toJson()]));

  /// Adds [run], keeping only the best run per board and dropping daily
  /// runs the server would no longer accept (older than yesterday).
  Future<void> add(RunSubmission run, DateTime today) {
    final byBoard = <String, RunSubmission>{};
    for (final existing in [...read(), run]) {
      final current = byBoard[existing.boardId];
      if (current == null || existing.score > current.score) {
        byBoard[existing.boardId] = existing;
      }
    }
    final runs = prune(byBoard.values.toList(), today);
    return write(runs.length > maxRuns ? runs.sublist(0, maxRuns) : runs);
  }

  static List<RunSubmission> prune(List<RunSubmission> runs, DateTime today) {
    final yesterday = DailyDate.key(
      DailyDate.dayOf(today).subtract(const Duration(days: 1)),
    );
    return [
      for (final run in runs)
        if (run.mode != GameMode.daily || run.day.compareTo(yesterday) >= 0)
          run,
    ];
  }
}

final pendingRunStoreProvider = Provider<PendingRunStore>(
  (ref) => PendingRunStore(ref.watch(settingsBoxProvider)),
);

/// Sends finished games to the leaderboard, keeping them on the device
/// while offline and retrying when the player is back.
class ScoreSubmitter extends Notifier<SubmissionStatus?> {
  bool _flushing = false;

  @override
  SubmissionStatus? build() {
    if (ref.watch(leaderboardRepositoryProvider) == null) return null;
    ref.listen(currentUserProvider.select((user) => user?.uid), (
      previous,
      uid,
    ) {
      if (uid != null && uid != previous) unawaited(flush());
    });
    return null;
  }

  /// Submits a just-finished game. Games scoring 0 are not submitted.
  Future<void> submitGame(GameResult result) async {
    final repository = ref.read(leaderboardRepositoryProvider);
    if (repository == null) return;
    state = null;
    if (result.score <= 0 || result.answers.isEmpty) return;
    final run = RunSubmission(
      mode: result.mode,
      day: DailyDate.key(result.startedAt ?? ref.read(clockProvider)()),
      score: result.score,
      answers: result.answers,
      gameId: result.gameId.isEmpty ? null : result.gameId,
      revivedAt: result.revivedAt,
    );
    if (ref.read(currentUserProvider) == null) {
      await _queue(run);
      return;
    }
    state = const SubmissionStatus(SubmissionPhase.sending);
    // The server only accepts power-ups it has already been told about.
    if (result.powerUpsUsed.isNotEmpty) {
      await ref.read(walletControllerProvider.notifier).sync();
    }
    try {
      final submitted = await repository.submit(run);
      if (!ref.mounted) return;
      state = SubmissionStatus(
        SubmissionPhase.submitted,
        rank: submitted.rank,
        best: submitted.best,
      );
    } on LeaderboardFailure catch (failure) {
      if (failure.retryable) {
        await _queue(run);
      } else {
        _reportRejection(failure);
        if (ref.mounted) {
          state = SubmissionStatus(
            SubmissionPhase.rejected,
            message: failure.message,
          );
        }
      }
    }
  }

  Future<void> _queue(RunSubmission run) async {
    await ref.read(pendingRunStoreProvider).add(run, ref.read(clockProvider)());
    if (ref.mounted) state = const SubmissionStatus(SubmissionPhase.queued);
  }

  /// Sends queued runs. Stops at the first temporary failure (still
  /// offline) and drops runs the server refuses.
  Future<void> flush() async {
    final repository = ref.read(leaderboardRepositoryProvider);
    if (repository == null || _flushing) return;
    if (ref.read(currentUserProvider) == null) return;
    _flushing = true;
    try {
      await ref.read(walletControllerProvider.notifier).sync();
      final store = ref.read(pendingRunStoreProvider);
      final remaining = PendingRunStore.prune(
        store.read(),
        ref.read(clockProvider)(),
      );
      while (remaining.isNotEmpty) {
        final run = remaining.first;
        try {
          await repository.submit(run);
        } on LeaderboardFailure catch (failure) {
          if (failure.retryable) break;
          _reportRejection(failure);
        }
        remaining.removeAt(0);
      }
      await store.write(remaining);
    } finally {
      _flushing = false;
    }
  }

  /// The app computed a score the server disagrees with: that is a bug (or
  /// tampering) worth seeing in the logs.
  static void _reportRejection(LeaderboardFailure failure) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: failure,
        library: 'leaderboard',
        context: ErrorDescription('submitting a score'),
        silent: true,
      ),
    );
  }
}

final scoreSubmitterProvider =
    NotifierProvider<ScoreSubmitter, SubmissionStatus?>(ScoreSubmitter.new);
