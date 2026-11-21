import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:think_fast/core/constants/app_info.dart';

void main() {
  test('AppInfo.version matches pubspec.yaml', () {
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+\d+',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(match, isNotNull);
    expect(AppInfo.version, match!.group(1));
  });

  test('signing secrets and per-build settings are never committed', () {
    final ignore = File('.gitignore').readAsStringSync();
    for (final entry in [
      '/android/key.properties',
      '*.jks',
      '/config/firebase.json',
      '/android/admob.properties',
      '/ios/Flutter/Firebase.xcconfig',
    ]) {
      expect(ignore, contains(entry), reason: entry);
    }
  });

  test('Android and iOS share the app id', () {
    expect(
      File('android/app/build.gradle.kts').readAsStringSync(),
      contains('applicationId = "com.thinkfast.game"'),
    );
    expect(
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
      contains('PRODUCT_BUNDLE_IDENTIFIER = com.thinkfast.game;'),
    );
  });

  test('iOS declares what the stores check', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in [
      'GADApplicationIdentifier',
      'NSUserTrackingUsageDescription',
      'SKAdNetworkItems',
      'ITSAppUsesNonExemptEncryption',
    ]) {
      expect(plist, contains(key), reason: key);
    }
    expect(File('ios/Runner/PrivacyInfo.xcprivacy').existsSync(), isTrue);
    expect(
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
      contains('PrivacyInfo.xcprivacy in Resources'),
    );
  });
}
