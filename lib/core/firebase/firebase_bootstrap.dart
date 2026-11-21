import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firebase_config.dart';

/// Whether Firebase was initialised at start-up. False in offline builds
/// (no config) and in tests, so every online feature has an offline
/// fallback. Overridden in `main`.
final firebaseReadyProvider = Provider<bool>((ref) => false);

/// The Firebase project settings of this build.
final firebaseConfigProvider = Provider<FirebaseConfig>(
  (ref) => const FirebaseConfig.fromEnvironment(),
);

/// Region the Cloud Functions are deployed to (see `functions/src/index.ts`).
const String functionsRegion = 'us-central1';

abstract final class FirebaseBootstrap {
  /// App Check proves requests come from the genuine app (Play Integrity on
  /// Android, App Attest on iOS, reCAPTCHA v3 on the web), so the server can
  /// refuse scripted leaderboard or purchase calls. Debug builds use debug
  /// providers (register the printed debug token in the Firebase console).
  /// Failing to activate never blocks the game; it is reported.
  static Future<void> _activateAppCheck(FirebaseConfig config) async {
    if (kIsWeb && config.appCheckWebSiteKey.isEmpty) return;
    try {
      await FirebaseAppCheck.instance.activate(
        providerWeb: kIsWeb
            ? ReCaptchaV3Provider(config.appCheckWebSiteKey)
            : null,
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode
            ? const AppleDebugProvider()
            : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'app check',
          silent: true,
        ),
      );
    }
  }

  /// Initialises Firebase when this build has settings for the current
  /// platform. Returns whether online features are available.
  ///
  /// Never throws: a failure is reported (not swallowed) and the game simply
  /// stays offline, because offline play must always work.
  static Future<bool> init(FirebaseConfig config) async {
    final options = config.optionsFor(
      isWeb: kIsWeb,
      platform: defaultTargetPlatform,
    );
    if (options == null) {
      debugPrint('Firebase not configured for this build; running offline.');
      return false;
    }
    try {
      await Firebase.initializeApp(options: options);
      await _activateAppCheck(config);
      if (config.usesEmulator) {
        final host = config.emulatorHost;
        await FirebaseAuth.instance.useAuthEmulator(host, 9099);
        FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
        FirebaseFunctions.instanceFor(region: functionsRegion)
            .useFunctionsEmulator(host, 5001);
      }
      return true;
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'firebase bootstrap',
          context: ErrorDescription(
            'initialising Firebase; online features are disabled',
          ),
        ),
      );
      return false;
    }
  }
}
