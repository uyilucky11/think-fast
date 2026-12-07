import 'package:flutter/foundation.dart';

/// Store product ids. Create a product with this id in both Google Play
/// Console (one-time product) and App Store Connect (non-consumable).
/// Coin packs are listed in `CoinPack` (lib/features/shop/domain).
abstract final class Products {
  static const String removeAds = 'remove_ads';
}

/// AdMob ad unit ids for this build, supplied like the Firebase settings:
///
/// ```sh
/// flutter run --dart-define-from-file=config/firebase.json
/// ```
///
/// Debug and profile builds fall back to Google's public test units, so ads
/// can be tried safely. Release builds without real ids show no ads at all
/// (test ads in production earn nothing).
class AdUnits {
  const AdUnits({required this.interstitial, required this.rewarded});

  final String interstitial;
  final String rewarded;

  bool get isConfigured => interstitial.isNotEmpty && rewarded.isNotEmpty;

  // https://developers.google.com/admob/flutter/test-ads
  static const AdUnits androidTest = AdUnits(
    interstitial: 'ca-app-pub-3940256099942544/1033173712',
    rewarded: 'ca-app-pub-3940256099942544/5224354917',
  );
  static const AdUnits iosTest = AdUnits(
    interstitial: 'ca-app-pub-3940256099942544/4411468910',
    rewarded: 'ca-app-pub-3940256099942544/1712485313',
  );

  static AdUnits forPlatform(
    TargetPlatform platform, {
    bool release = kReleaseMode,
  }) {
    final isIos = platform == TargetPlatform.iOS;
    final configured = isIos
        ? const AdUnits(
            interstitial: String.fromEnvironment('ADMOB_IOS_INTERSTITIAL_ID'),
            rewarded: String.fromEnvironment('ADMOB_IOS_REWARDED_ID'),
          )
        : const AdUnits(
            interstitial: String.fromEnvironment(
              'ADMOB_ANDROID_INTERSTITIAL_ID',
            ),
            rewarded: String.fromEnvironment('ADMOB_ANDROID_REWARDED_ID'),
          );
    if (configured.isConfigured || release) return configured;
    return isIos ? iosTest : androidTest;
  }
}
