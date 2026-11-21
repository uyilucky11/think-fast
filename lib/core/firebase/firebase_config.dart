import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase project settings, supplied at build time so nothing
/// project-specific is committed to the repository:
///
/// ```sh
/// flutter run --dart-define-from-file=config/firebase.json
/// ```
///
/// See `config/firebase.example.json` for the keys. When they are missing
/// the app runs fully offline (no accounts, sync or leaderboards).
class FirebaseConfig {
  const FirebaseConfig({
    required this.projectId,
    required this.messagingSenderId,
    required this.androidApiKey,
    required this.androidAppId,
    required this.webApiKey,
    required this.webAppId,
    required this.iosApiKey,
    required this.iosAppId,
    required this.iosBundleId,
    required this.authDomain,
    required this.storageBucket,
    required this.googleServerClientId,
    required this.googleIosClientId,
    required this.emulatorHost,
    this.appCheckWebSiteKey = '',
  });

  /// Reads the `--dart-define` values baked into this build.
  const FirebaseConfig.fromEnvironment()
    : projectId = const String.fromEnvironment('FIREBASE_PROJECT_ID'),
      messagingSenderId = const String.fromEnvironment(
        'FIREBASE_MESSAGING_SENDER_ID',
      ),
      androidApiKey = const String.fromEnvironment('FIREBASE_ANDROID_API_KEY'),
      androidAppId = const String.fromEnvironment('FIREBASE_ANDROID_APP_ID'),
      webApiKey = const String.fromEnvironment('FIREBASE_WEB_API_KEY'),
      webAppId = const String.fromEnvironment('FIREBASE_WEB_APP_ID'),
      iosApiKey = const String.fromEnvironment('FIREBASE_IOS_API_KEY'),
      iosAppId = const String.fromEnvironment('FIREBASE_IOS_APP_ID'),
      iosBundleId = const String.fromEnvironment('FIREBASE_IOS_BUNDLE_ID'),
      authDomain = const String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
      storageBucket = const String.fromEnvironment('FIREBASE_STORAGE_BUCKET'),
      googleServerClientId = const String.fromEnvironment(
        'GOOGLE_SERVER_CLIENT_ID',
      ),
      googleIosClientId = const String.fromEnvironment('GOOGLE_IOS_CLIENT_ID'),
      emulatorHost = const String.fromEnvironment('FIREBASE_EMULATOR_HOST'),
      appCheckWebSiteKey = const String.fromEnvironment(
        'APP_CHECK_WEB_SITE_KEY',
      );

  final String projectId;
  final String messagingSenderId;
  final String androidApiKey;
  final String androidAppId;
  final String webApiKey;
  final String webAppId;
  final String iosApiKey;
  final String iosAppId;
  final String iosBundleId;
  final String authDomain;
  final String storageBucket;

  /// OAuth "Web client" id; Google Sign-In on Android needs it to issue an
  /// ID token Firebase accepts.
  final String googleServerClientId;

  /// OAuth "iOS client" id (GoogleService-Info.plist `CLIENT_ID`); Google
  /// Sign-In on iPhone needs it besides [googleServerClientId].
  final String googleIosClientId;

  /// When set (e.g. `localhost` or `10.0.2.2` from the Android emulator),
  /// Auth, Firestore and Functions talk to the local Firebase emulators.
  final String emulatorHost;

  /// reCAPTCHA v3 site key for App Check on the web (optional).
  final String appCheckWebSiteKey;

  bool get usesEmulator => emulatorHost.isNotEmpty;

  /// Options for the platform this build runs on, or null when this build
  /// has no Firebase settings for it (the app then stays offline).
  FirebaseOptions? optionsFor({
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (projectId.isEmpty || messagingSenderId.isEmpty) return null;
    if (isWeb) {
      if (webApiKey.isEmpty || webAppId.isEmpty) return null;
      return FirebaseOptions(
        apiKey: webApiKey,
        appId: webAppId,
        messagingSenderId: messagingSenderId,
        projectId: projectId,
        authDomain: authDomain.isEmpty ? null : authDomain,
        storageBucket: storageBucket.isEmpty ? null : storageBucket,
      );
    }
    switch (platform) {
      case TargetPlatform.android:
        if (androidApiKey.isEmpty || androidAppId.isEmpty) return null;
        return FirebaseOptions(
          apiKey: androidApiKey,
          appId: androidAppId,
          messagingSenderId: messagingSenderId,
          projectId: projectId,
          storageBucket: storageBucket.isEmpty ? null : storageBucket,
        );
      case TargetPlatform.iOS:
        if (iosApiKey.isEmpty || iosAppId.isEmpty) return null;
        return FirebaseOptions(
          apiKey: iosApiKey,
          appId: iosAppId,
          messagingSenderId: messagingSenderId,
          projectId: projectId,
          storageBucket: storageBucket.isEmpty ? null : storageBucket,
          iosBundleId: iosBundleId.isEmpty ? null : iosBundleId,
          iosClientId: googleIosClientId.isEmpty ? null : googleIosClientId,
        );
      default:
        return null;
    }
  }
}
