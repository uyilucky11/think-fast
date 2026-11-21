import 'dart:async';

import 'app_user.dart';

/// How a Google or Apple sign-in ended.
enum SignInOutcome {
  /// The guest account was upgraded: same account, progress kept.
  linked,

  /// The account already existed (e.g. from another device); the player is
  /// now signed in to it and this device's progress is merged in.
  switchedAccount,

  /// The player closed the sign-in dialog.
  cancelled,
}

/// A sign-in problem worth telling the player about.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  /// Short, player-facing explanation.
  final String message;

  @override
  String toString() => 'AuthFailure: $message';
}

/// Player accounts. The game works without one; an account only adds cloud
/// sync and leaderboards.
abstract interface class AuthRepository {
  /// False when this build has no online features.
  bool get isAvailable;

  /// Sign in with Apple is offered on iPhone and iPad (the App Store
  /// requires it next to Google sign-in).
  bool get supportsAppleSignIn;

  AppUser? get currentUser;

  /// Emits the current user immediately, then on every change.
  Stream<AppUser?> authStateChanges();

  /// Creates (or restores) a guest account.
  Future<AppUser> signInAnonymously();

  /// Signs in with Google, upgrading the current guest account when there
  /// is one. Throws [AuthFailure] on errors the player should see.
  Future<SignInOutcome> signInWithGoogle();

  /// Like [signInWithGoogle], with Apple.
  Future<SignInOutcome> signInWithApple();

  /// Signs out. The game then continues with a fresh guest account; the
  /// progress on this device is kept.
  Future<void> signOut();

  /// Permanently deletes the account, its cloud save and its leaderboard
  /// scores (required by both app stores), then continues as a new guest.
  /// Progress stored on this device is not touched. Throws [AuthFailure].
  Future<void> deleteAccount();
}

/// Used when Firebase isn't configured or failed to start: no accounts.
class OfflineAuthRepository implements AuthRepository {
  const OfflineAuthRepository();

  static const AuthFailure _unavailable = AuthFailure(
    'Online features are not available in this version of the game.',
  );

  @override
  bool get isAvailable => false;

  @override
  bool get supportsAppleSignIn => false;

  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> authStateChanges() => Stream.value(null);

  @override
  Future<AppUser> signInAnonymously() => Future.error(_unavailable);

  @override
  Future<SignInOutcome> signInWithGoogle() => Future.error(_unavailable);

  @override
  Future<SignInOutcome> signInWithApple() => Future.error(_unavailable);

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() => Future.error(_unavailable);
}
