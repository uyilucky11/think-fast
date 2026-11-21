import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../leaderboard/application/score_submitter.dart';
import '../../progress/application/progress_sync.dart';
import 'account_controller.dart';

/// Starts the online features (guest sign-in, cloud sync, queued scores)
/// and refreshes them when the app returns to the foreground. All of it is
/// skipped in offline builds, and none of it blocks gameplay.
class OnlineServices {
  OnlineServices(this._ref);

  final Ref _ref;

  bool get isAvailable => _ref.read(authRepositoryProvider).isAvailable;

  /// Signing in triggers a sync and a flush of queued scores (both listen
  /// for account changes).
  Future<void> start() async {
    if (!isAvailable) return;
    await _ref.read(accountControllerProvider.notifier).ensureSignedIn();
  }

  Future<void> refresh() async {
    if (!isAvailable) return;
    await _ref.read(accountControllerProvider.notifier).ensureSignedIn();
    await Future.wait([
      _ref.read(progressSyncProvider.notifier).sync(),
      _ref.read(scoreSubmitterProvider.notifier).flush(),
    ]);
  }
}

final onlineServicesProvider = Provider<OnlineServices>(OnlineServices.new);
