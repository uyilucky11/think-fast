import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../domain/monetization_config.dart';

/// Full-screen ads. Everything here fails soft: an ad that can't load or
/// show simply doesn't appear, and the game carries on.
abstract interface class AdService {
  /// Asks for consent where the law requires it (GDPR etc., and Apple's
  /// tracking prompt on iOS), then starts the ads SDK. Returns whether ads
  /// may be requested.
  Future<bool> initialize();

  /// Whether the player should be offered a "privacy options" entry point
  /// (required when the consent form applies to them).
  Future<bool> privacyOptionsRequired();

  Future<void> showPrivacyOptions();

  void loadInterstitial();

  /// Shows a loaded interstitial; completes when it is dismissed (false if
  /// none was ready).
  Future<bool> showInterstitial();

  bool get rewardedReady;

  /// Called whenever [rewardedReady] may have changed.
  set onRewardedReadyChanged(VoidCallback? listener);

  void loadRewarded();

  /// Shows a loaded rewarded ad; completes with true only if the player
  /// watched long enough to earn the reward.
  Future<bool> showRewarded();
}

/// No ads: web, desktop, tests.
class NoAdService implements AdService {
  const NoAdService();

  @override
  Future<bool> initialize() async => false;

  @override
  Future<bool> privacyOptionsRequired() async => false;

  @override
  Future<void> showPrivacyOptions() async {}

  @override
  void loadInterstitial() {}

  @override
  Future<bool> showInterstitial() async => false;

  @override
  bool get rewardedReady => false;

  @override
  set onRewardedReadyChanged(VoidCallback? listener) {}

  @override
  void loadRewarded() {}

  @override
  Future<bool> showRewarded() async => false;
}

/// Google AdMob, with Google's User Messaging Platform for consent.
class GoogleMobileAdsService implements AdService {
  GoogleMobileAdsService(this.units);

  final AdUnits units;
  InterstitialAd? _interstitial;
  RewardedAd? _rewarded;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;
  bool _canRequestAds = false;
  VoidCallback? _rewardedListener;

  @override
  Future<bool> initialize() async {
    if (!units.isConfigured) return false;
    final consent = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((error) {
          if (error != null) _report('consent form', error.message);
          if (!consent.isCompleted) consent.complete();
        });
      },
      (error) {
        // Offline or misconfigured: fall back to any consent given before.
        _report('consent update', error.message);
        if (!consent.isCompleted) consent.complete();
      },
    );
    await consent.future;
    _canRequestAds = await ConsentInformation.instance.canRequestAds();
    if (!_canRequestAds) return false;
    await MobileAds.instance.initialize();
    return true;
  }

  @override
  Future<bool> privacyOptionsRequired() async =>
      await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
      PrivacyOptionsRequirementStatus.required;

  @override
  Future<void> showPrivacyOptions() async {
    final done = Completer<void>();
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) _report('privacy options', error.message);
      done.complete();
    });
    await done.future;
    _canRequestAds = await ConsentInformation.instance.canRequestAds();
  }

  @override
  void loadInterstitial() {
    if (!_canRequestAds || _interstitial != null || _loadingInterstitial) {
      return;
    }
    _loadingInterstitial = true;
    unawaited(
      InterstitialAd.load(
        adUnitId: units.interstitial,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingInterstitial = false;
            _interstitial = ad;
          },
          onAdFailedToLoad: (error) {
            _loadingInterstitial = false;
            _report('interstitial load', error.message);
          },
        ),
      ),
    );
  }

  @override
  Future<bool> showInterstitial() async {
    final ad = _interstitial;
    if (ad == null) return false;
    _interstitial = null;
    final closed = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        unawaited(ad.dispose());
        closed.complete(true);
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _report('interstitial show', error.message);
        unawaited(ad.dispose());
        closed.complete(false);
      },
    );
    await ad.show();
    return closed.future;
  }

  @override
  bool get rewardedReady => _rewarded != null;

  @override
  set onRewardedReadyChanged(VoidCallback? listener) =>
      _rewardedListener = listener;

  @override
  void loadRewarded() {
    if (!_canRequestAds || _rewarded != null || _loadingRewarded) return;
    _loadingRewarded = true;
    unawaited(
      RewardedAd.load(
        adUnitId: units.rewarded,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingRewarded = false;
            _rewarded = ad;
            _rewardedListener?.call();
          },
          onAdFailedToLoad: (error) {
            _loadingRewarded = false;
            _report('rewarded load', error.message);
          },
        ),
      ),
    );
  }

  @override
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null) return false;
    _rewarded = null;
    _rewardedListener?.call();
    var earned = false;
    final closed = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        unawaited(ad.dispose());
        closed.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _report('rewarded show', error.message);
        unawaited(ad.dispose());
        closed.complete(false);
      },
    );
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    return closed.future;
  }

  /// Ad failures are routine (no fill, offline); log them, don't crash.
  static void _report(String what, String message) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: 'Ads: $what failed: $message',
        library: 'ads',
        silent: true,
      ),
    );
  }
}
