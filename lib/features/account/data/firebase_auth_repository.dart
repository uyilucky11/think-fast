import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/app_user.dart';
import '../domain/auth_repository.dart';

/// Firebase Authentication: an automatic guest account that can be upgraded
/// to Google (Android, iOS, web) or Apple (iOS) without losing progress.
///
/// * Web: Google uses Firebase's popup.
/// * Android/iOS: Google uses the native account picker (`google_sign_in`),
///   which needs the OAuth web client id ([googleServerClientId]); iOS also
///   needs its own iOS client id ([googleIosClientId]).
/// * iOS: Apple uses Firebase's native Sign in with Apple flow.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    required this._auth,
    required this._functions,
    required this.googleServerClientId,
    this.googleIosClientId = '',
    GoogleSignIn? googleSignIn,
    TargetPlatform? platform,
  }) : _google = googleSignIn ?? GoogleSignIn.instance,
       _platform = platform ?? defaultTargetPlatform;

  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;
  final GoogleSignIn _google;
  final TargetPlatform _platform;
  final String googleServerClientId;
  final String googleIosClientId;
  Future<void>? _googleInit;

  bool get _isIos => !kIsWeb && _platform == TargetPlatform.iOS;

  @override
  bool get isAvailable => true;

  @override
  bool get supportsAppleSignIn => _isIos;

  @override
  AppUser? get currentUser => _toAppUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() =>
      // userChanges also fires when the profile changes (e.g. after linking
      // Google adds a display name).
      _auth.userChanges().map(_toAppUser);

  @override
  Future<AppUser> signInAnonymously() async {
    final existing = _auth.currentUser;
    if (existing != null) return _toAppUser(existing)!;
    try {
      final credential = await _auth.signInAnonymously();
      return _toAppUser(credential.user)!;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_messageFor(e));
    }
  }

  @override
  Future<SignInOutcome> signInWithGoogle() async {
    try {
      return kIsWeb ? await _webGoogleSignIn() : await _nativeGoogleSignIn();
    } on FirebaseAuthException catch (e) {
      if (_isCancel(e)) return SignInOutcome.cancelled;
      throw AuthFailure(_messageFor(e));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return SignInOutcome.cancelled;
      }
      throw AuthFailure(
        e.code == GoogleSignInExceptionCode.clientConfigurationError ||
                e.code == GoogleSignInExceptionCode.providerConfigurationError
            ? 'Google sign-in is not set up correctly for this app.'
            : 'Google sign-in failed. Please try again.',
      );
    }
  }

  Future<SignInOutcome> _webGoogleSignIn() async {
    final provider = GoogleAuthProvider();
    final user = _auth.currentUser;
    if (user == null) {
      await _auth.signInWithPopup(provider);
      return SignInOutcome.switchedAccount;
    }
    try {
      await user.linkWithPopup(provider);
      await _refreshToken();
      return SignInOutcome.linked;
    } on FirebaseAuthException catch (e) {
      final credential = e.credential;
      if (e.code == 'credential-already-in-use' && credential != null) {
        await _auth.signInWithCredential(credential);
        return SignInOutcome.switchedAccount;
      }
      rethrow;
    }
  }

  Future<SignInOutcome> _nativeGoogleSignIn() async {
    if (googleServerClientId.isEmpty || (_isIos && googleIosClientId.isEmpty)) {
      throw const AuthFailure(
        'Google sign-in is not set up for this build (missing client id).',
      );
    }
    await (_googleInit ??= _google.initialize(
      clientId: _isIos ? googleIosClientId : null,
      serverClientId: googleServerClientId,
    ));
    final account = await _google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const AuthFailure('Google did not return a sign-in token.');
    }
    return _linkOrSwitch(GoogleAuthProvider.credential(idToken: idToken));
  }

  /// Upgrades the current guest with [credential], or switches to the
  /// existing account that already owns it.
  Future<SignInOutcome> _linkOrSwitch(AuthCredential credential) async {
    final user = _auth.currentUser;
    if (user == null) {
      await _auth.signInWithCredential(credential);
      return SignInOutcome.switchedAccount;
    }
    try {
      await user.linkWithCredential(credential);
      await _refreshToken();
      return SignInOutcome.linked;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use') {
        await _auth.signInWithCredential(e.credential ?? credential);
        return SignInOutcome.switchedAccount;
      }
      rethrow;
    }
  }

  @override
  Future<SignInOutcome> signInWithApple() async {
    if (!_isIos) {
      throw const AuthFailure('Sign in with Apple is only available on iOS.');
    }
    final provider = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    try {
      final user = _auth.currentUser;
      if (user == null) {
        await _auth.signInWithProvider(provider);
        return SignInOutcome.switchedAccount;
      }
      try {
        await user.linkWithProvider(provider);
        await _refreshToken();
        return SignInOutcome.linked;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'credential-already-in-use') rethrow;
        final credential = e.credential;
        if (credential != null) {
          await _auth.signInWithCredential(credential);
        } else {
          await _auth.signInWithProvider(provider);
        }
        return SignInOutcome.switchedAccount;
      }
    } on FirebaseAuthException catch (e) {
      if (_isCancel(e)) return SignInOutcome.cancelled;
      throw AuthFailure(_messageFor(e));
    }
  }

  /// After linking, the ID token must be refreshed so the server sees the
  /// player's new name instead of the guest name.
  Future<void> _refreshToken() async {
    await _auth.currentUser?.reload();
    await _auth.currentUser?.getIdToken(true);
  }

  @override
  Future<void> signOut() async {
    await _signOutOfGoogle();
    await _auth.signOut();
    await signInAnonymously();
  }

  Future<void> _signOutOfGoogle({bool disconnect = false}) async {
    if (kIsWeb || _googleInit == null) return;
    try {
      await (disconnect ? _google.disconnect() : _google.signOut());
    } on GoogleSignInException catch (e, stack) {
      // Not fatal: the Firebase sign-out is what matters. Still report.
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: stack, silent: true),
      );
    }
  }

  @override
  Future<void> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      // Apple requires apps to revoke Sign in with Apple tokens when the
      // account is deleted; that needs a fresh authorisation code.
      if (_isIos && user.providerData.any((p) => p.providerId == 'apple.com')) {
        final reauth = await user.reauthenticateWithProvider(
          AppleAuthProvider(),
        );
        final code = reauth.additionalUserInfo?.authorizationCode;
        if (code != null) await _auth.revokeTokenWithAuthorizationCode(code);
      }
      // The server deletes the cloud save, leaderboard scores and the
      // account itself (clients may not delete leaderboard entries).
      await _functions
          .httpsCallable(
            'deleteAccount',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
          )
          .call<Map<String, dynamic>>();
    } on FirebaseAuthException catch (e) {
      if (_isCancel(e)) {
        throw const AuthFailure('Account deletion was cancelled.');
      }
      throw AuthFailure(_messageFor(e));
    } on FirebaseFunctionsException catch (e) {
      throw AuthFailure(
        e.code == 'unavailable' || e.code == 'deadline-exceeded'
            ? 'No internet connection. Your account was not deleted.'
            : 'Could not delete the account (${e.code}). Please try again.',
      );
    }
    await _signOutOfGoogle(disconnect: true);
    await _auth.signOut();
    await signInAnonymously();
  }

  static bool _isCancel(FirebaseAuthException e) => const {
    'popup-closed-by-user',
    'cancelled-popup-request',
    'web-context-canceled',
    'web-context-cancelled',
    'canceled',
    'cancelled',
    'user-cancelled',
  }.contains(e.code);

  static AppUser? _toAppUser(User? user) {
    if (user == null) return null;
    final providers = {for (final p in user.providerData) p.providerId};
    final method = user.isAnonymous
        ? SignInMethod.guest
        : providers.contains('google.com')
        ? SignInMethod.google
        : providers.contains('apple.com')
        ? SignInMethod.apple
        : SignInMethod.google;
    return AppUser(
      uid: user.uid,
      method: method,
      displayName: user.displayName,
      email: user.email,
    );
  }

  static String _messageFor(FirebaseAuthException e) => switch (e.code) {
    'network-request-failed' => 'No internet connection.',
    'too-many-requests' => 'Too many attempts. Please wait and try again.',
    'user-disabled' => 'This account has been disabled.',
    'operation-not-allowed' =>
      'This sign-in method is not enabled for the game yet.',
    'account-exists-with-different-credential' =>
      'This email is already used by another sign-in method.',
    _ => 'Sign-in failed (${e.code}).',
  };
}
