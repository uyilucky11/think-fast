import 'dart:async';

import 'package:think_fast/features/account/domain/app_user.dart';
import 'package:think_fast/features/account/domain/auth_repository.dart';
import 'package:think_fast/features/leaderboard/data/leaderboard_repository.dart';
import 'package:think_fast/features/leaderboard/domain/leaderboard.dart';
import 'package:think_fast/features/progress/data/cloud_progress_store.dart';

/// In-memory accounts that behave like Firebase Auth's guest + Google flow.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this._user});

  final StreamController<AppUser?> _changes = StreamController.broadcast();
  AppUser? _user;
  int _guests = 0;

  /// What the next Google sign-in does.
  SignInOutcome googleOutcome = SignInOutcome.linked;

  /// When set, the next sign-in throws it.
  AuthFailure? failNext;

  /// Signed-in Google account used by [signInWithGoogle].
  String googleUid = 'google-uid';

  @override
  bool get isAvailable => true;

  /// Set true to behave like an iPhone.
  bool apple = false;

  /// Uids whose accounts were deleted.
  final List<String> deleted = [];

  @override
  bool get supportsAppleSignIn => apple;

  @override
  AppUser? get currentUser => _user;

  /// Like Firebase: emits the current user on listen, then every change
  /// (subscribing at once so no change is missed).
  @override
  Stream<AppUser?> authStateChanges() {
    StreamSubscription<AppUser?>? subscription;
    late final StreamController<AppUser?> controller;
    controller = StreamController<AppUser?>(
      onListen: () {
        controller.add(_user);
        subscription = _changes.stream.listen(controller.add);
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  void _set(AppUser? user) {
    _user = user;
    _changes.add(user);
  }

  @override
  Future<AppUser> signInAnonymously() async {
    if (failNext case final failure?) {
      failNext = null;
      throw failure;
    }
    if (_user case final user?) return user;
    final user = AppUser(
      uid: 'guest${++_guests}xyz',
      method: SignInMethod.guest,
    );
    _set(user);
    return user;
  }

  @override
  Future<SignInOutcome> signInWithGoogle() async {
    if (failNext case final failure?) {
      failNext = null;
      throw failure;
    }
    switch (googleOutcome) {
      case SignInOutcome.cancelled:
        break;
      case SignInOutcome.linked:
        _set(
          AppUser(
            uid: _user?.uid ?? googleUid,
            method: SignInMethod.google,
            displayName: 'Ada Lovelace',
            email: 'ada@example.com',
          ),
        );
      case SignInOutcome.switchedAccount:
        _set(
          AppUser(
            uid: googleUid,
            method: SignInMethod.google,
            displayName: 'Ada Lovelace',
            email: 'ada@example.com',
          ),
        );
    }
    return googleOutcome;
  }

  @override
  Future<SignInOutcome> signInWithApple() async {
    if (failNext case final failure?) {
      failNext = null;
      throw failure;
    }
    if (googleOutcome == SignInOutcome.cancelled) return googleOutcome;
    // Apple users may hide their name and email.
    _set(
      AppUser(
        uid: googleOutcome == SignInOutcome.linked
            ? (_user?.uid ?? 'apple-uid')
            : 'apple-uid',
        method: SignInMethod.apple,
      ),
    );
    return googleOutcome;
  }

  @override
  Future<void> signOut() async {
    _set(null);
    await signInAnonymously();
  }

  @override
  Future<void> deleteAccount() async {
    if (failNext case final failure?) {
      failNext = null;
      throw failure;
    }
    if (_user case final user?) deleted.add(user.uid);
    _set(null);
    await signInAnonymously();
  }

  /// Simulates the session ending without a sign-in (e.g. no internet).
  void signOutQuietly() => _set(null);
}

/// Cloud saves in a map.
class FakeCloudProgressStore implements CloudProgressStore {
  final Map<String, Map<String, Object>> docs = {};
  int saves = 0;

  /// When set, the next call throws it.
  Object? failNext;

  void _maybeFail() {
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
  }

  @override
  Future<Map<String, Object>?> fetch(String uid) async {
    _maybeFail();
    final doc = docs[uid];
    return doc == null ? null : {...doc};
  }

  @override
  Future<void> save(String uid, Map<String, Object> records) async {
    _maybeFail();
    saves++;
    docs[uid] = {...records};
  }
}

/// A leaderboard server that accepts what it's told to.
class FakeLeaderboardRepository implements LeaderboardRepository {
  final List<RunSubmission> submitted = [];
  final Map<String, List<LeaderboardEntry>> boards = {};
  final List<String> loaded = [];

  /// Failures thrown by the next submissions, in order.
  final List<LeaderboardFailure> failures = [];

  /// Thrown by [load] when set.
  Object? loadError;

  int rank = 4;

  @override
  Future<SubmitResult> submit(RunSubmission run) async {
    if (failures.isNotEmpty) throw failures.removeAt(0);
    submitted.add(run);
    return SubmitResult(best: run.score, rank: rank);
  }

  @override
  Future<LeaderboardPage> load(
    String boardId, {
    String? uid,
    int limit = 50,
  }) async {
    loaded.add(boardId);
    if (loadError case final error?) throw error;
    final all = boards[boardId] ?? const [];
    final top = all.take(limit).toList();
    LeaderboardEntry? mine;
    for (final entry in all) {
      if (entry.uid == uid) mine = entry;
    }
    return LeaderboardPage(entries: top, mine: mine);
  }
}
