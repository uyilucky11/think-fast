import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/core/firebase/firebase_config.dart';
import 'package:think_fast/features/account/domain/app_user.dart';

void main() {
  const config = FirebaseConfig(
    projectId: 'demo-think-fast',
    messagingSenderId: '123',
    androidApiKey: 'android-key',
    androidAppId: '1:123:android:abc',
    webApiKey: 'web-key',
    webAppId: '1:123:web:abc',
    iosApiKey: 'ios-key',
    iosAppId: '1:123:ios:abc',
    iosBundleId: 'com.thinkfast.game',
    authDomain: 'demo-think-fast.firebaseapp.com',
    storageBucket: '',
    googleServerClientId: 'client',
    googleIosClientId: 'ios-client',
    emulatorHost: '',
  );

  group('FirebaseConfig', () {
    test('a build without settings stays offline', () {
      const empty = FirebaseConfig.fromEnvironment();
      expect(
        empty.optionsFor(isWeb: false, platform: TargetPlatform.android),
        isNull,
      );
      expect(
        empty.optionsFor(isWeb: true, platform: TargetPlatform.windows),
        isNull,
      );
    });

    test('picks the web or Android app', () {
      final web = config.optionsFor(
        isWeb: true,
        platform: TargetPlatform.windows,
      )!;
      expect(web.apiKey, 'web-key');
      expect(web.appId, '1:123:web:abc');
      expect(web.authDomain, 'demo-think-fast.firebaseapp.com');
      expect(web.storageBucket, isNull);

      final android = config.optionsFor(
        isWeb: false,
        platform: TargetPlatform.android,
      )!;
      expect(android.apiKey, 'android-key');
      expect(android.appId, '1:123:android:abc');
    });

    test('picks the iOS app with its bundle and Google client ids', () {
      final ios = config.optionsFor(
        isWeb: false,
        platform: TargetPlatform.iOS,
      )!;
      expect(ios.apiKey, 'ios-key');
      expect(ios.appId, '1:123:ios:abc');
      expect(ios.iosBundleId, 'com.thinkfast.game');
      expect(ios.iosClientId, 'ios-client');
    });

    test('platforms without settings (desktop) stay offline', () {
      expect(
        config.optionsFor(isWeb: false, platform: TargetPlatform.windows),
        isNull,
      );
    });
  });

  test('guests and nameless accounts get stable tags; others their name', () {
    expect(
      const AppUser(uid: 'abcd1234', method: SignInMethod.guest).publicName,
      'Guest-ABCD',
    );
    expect(
      const AppUser(
        uid: 'abcd1234',
        method: SignInMethod.google,
        displayName: ' Ada ',
      ).publicName,
      'Ada',
    );
    expect(
      const AppUser(uid: 'abcd1234', method: SignInMethod.apple).publicName,
      'Player-ABCD',
    );
  });
}
