import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../data/firebase_auth_repository.dart';
import '../domain/app_user.dart';
import '../domain/auth_repository.dart';

/// Firebase accounts when this build is online, otherwise no accounts.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (!ref.watch(firebaseReadyProvider)) return const OfflineAuthRepository();
  final config = ref.watch(firebaseConfigProvider);
  return FirebaseAuthRepository(
    auth: FirebaseAuth.instance,
    functions: FirebaseFunctions.instanceFor(region: functionsRegion),
    googleServerClientId: config.googleServerClientId,
    googleIosClientId: config.googleIosClientId,
  );
});

/// The signed-in player (null while signed out or offline).
final authStateProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

/// The signed-in player right now, without waiting for the stream.
final currentUserProvider = Provider<AppUser?>(
  (ref) =>
      ref.watch(authStateProvider).value ??
      ref.watch(authRepositoryProvider).currentUser,
);

/// What the account UI needs besides the user itself.
class AccountState {
  const AccountState({this.busy = false, this.error});

  /// A sign-in or sign-out is in progress.
  final bool busy;

  /// The last problem, shown to the player until the next attempt.
  final String? error;
}

/// Signs the player in (guest on first launch, Google on request) and out.
class AccountController extends Notifier<AccountState> {
  @override
  AccountState build() => const AccountState();

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  /// Makes sure there is an account, creating a guest one if needed. Called
  /// at start-up and when the app returns to the foreground; without an
  /// internet connection this fails quietly into [AccountState.error] and
  /// the game carries on offline.
  Future<void> ensureSignedIn() async {
    final repo = _repo;
    if (!repo.isAvailable || repo.currentUser != null) return;
    try {
      await repo.signInAnonymously();
      state = const AccountState();
    } on AuthFailure catch (e) {
      state = AccountState(error: e.message);
    }
  }

  /// Returns null when the player cancelled or something failed (the
  /// failure is in [AccountState.error]).
  Future<SignInOutcome?> signInWithGoogle() =>
      _signIn(() => _repo.signInWithGoogle());

  /// Same as [signInWithGoogle], with Apple (iOS).
  Future<SignInOutcome?> signInWithApple() =>
      _signIn(() => _repo.signInWithApple());

  Future<SignInOutcome?> _signIn(Future<SignInOutcome> Function() run) async {
    if (state.busy) return null;
    state = const AccountState(busy: true);
    try {
      final outcome = await run();
      state = const AccountState();
      return outcome == SignInOutcome.cancelled ? null : outcome;
    } on AuthFailure catch (e) {
      state = AccountState(error: e.message);
      return null;
    }
  }

  /// Deletes the account and its online data. Returns whether it worked
  /// (otherwise the reason is in [AccountState.error]).
  Future<bool> deleteAccount() async {
    if (state.busy) return false;
    state = const AccountState(busy: true);
    try {
      await _repo.deleteAccount();
      state = const AccountState();
      return true;
    } on AuthFailure catch (e) {
      state = AccountState(error: e.message);
      return false;
    }
  }

  Future<void> signOut() async {
    if (state.busy) return;
    state = const AccountState(busy: true);
    try {
      await _repo.signOut();
      state = const AccountState();
    } on AuthFailure catch (e) {
      state = AccountState(error: e.message);
    }
  }
}

final accountControllerProvider =
    NotifierProvider<AccountController, AccountState>(AccountController.new);
