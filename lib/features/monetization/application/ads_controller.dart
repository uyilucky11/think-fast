import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_sync.dart';
import '../../progress/data/progress_repository.dart';
import '../data/ad_service.dart';
import '../domain/interstitial_policy.dart';
import '../domain/monetization_config.dart';
import 'purchase_controller.dart';

final adServiceProvider = Provider<AdService>(
  (ref) => ref.watch(monetizationEnabledProvider)
      ? GoogleMobileAdsService(AdUnits.forPlatform(defaultTargetPlatform))
      : const NoAdService(),
);

final interstitialPolicyProvider = Provider<InterstitialPolicy>(
  (ref) => const InterstitialPolicy(),
);

class AdsState {
  const AdsState({
    this.ready = false,
    this.rewardedReady = false,
    this.privacyOptionsRequired = false,
  });

  /// Consent is settled and the SDK started.
  final bool ready;

  /// A "watch an ad for double XP" offer can be made now.
  final bool rewardedReady;

  /// Settings must offer "Privacy options" (consent applies to the player).
  final bool privacyOptionsRequired;
}

/// Decides when ads appear and hands out rewards.
///
/// The between-game counter and last-shown time are kept on the device so
/// the "every 3rd game, at most every 3 minutes" rule holds across
/// sessions.
class AdsController extends Notifier<AdsState> {
  static const String gamesSinceKey = 'ads_games_since_last';
  static const String lastShownKey = 'ads_last_shown_ms';

  @override
  AdsState build() {
    ref.listen(purchaseControllerProvider.select((p) => p.removeAds), (
      _,
      removeAds,
    ) {
      if (!removeAds) ref.read(adServiceProvider).loadInterstitial();
    });
    return const AdsState();
  }

  AdService get _ads => ref.read(adServiceProvider);

  bool get _removeAds => ref.read(purchaseControllerProvider).removeAds;

  /// Consent, then SDK start-up and first loads. Called once at start-up.
  Future<void> start() async {
    if (!ref.read(monetizationEnabledProvider)) return;
    final ads = _ads;
    try {
      final ready = await ads.initialize();
      if (!ref.mounted) return;
      final privacy = await ads.privacyOptionsRequired();
      if (!ref.mounted) return;
      ads.onRewardedReadyChanged = () {
        if (ref.mounted) _update(rewardedReady: ads.rewardedReady);
      };
      state = AdsState(
        ready: ready,
        rewardedReady: ads.rewardedReady,
        privacyOptionsRequired: privacy,
      );
      if (!ready) return;
      if (!_removeAds) ads.loadInterstitial();
      ads.loadRewarded();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'ads',
          silent: true,
        ),
      );
    }
  }

  void _update({bool? rewardedReady}) => state = AdsState(
    ready: state.ready,
    rewardedReady: rewardedReady ?? state.rewardedReady,
    privacyOptionsRequired: state.privacyOptionsRequired,
  );

  /// Counts a finished game towards the next interstitial.
  void gameFinished() {
    final box = ref.read(settingsBoxProvider);
    final since = box.get(gamesSinceKey);
    unawaited(box.put(gamesSinceKey, (since is int ? since : 0) + 1));
  }

  /// Called when the player leaves the results screen. Shows an
  /// interstitial if the policy allows; completes once it's closed, so the
  /// next game never starts underneath an ad.
  Future<void> maybeShowInterstitial() async {
    if (!state.ready) return;
    final box = ref.read(settingsBoxProvider);
    final since = box.get(gamesSinceKey);
    final lastMs = box.get(lastShownKey);
    final now = ref.read(clockProvider)();
    final show = ref
        .read(interstitialPolicyProvider)
        .shouldShow(
          removeAds: _removeAds,
          lifetimeGames: ref.read(progressRepositoryProvider).gamesPlayed,
          gamesSinceLastAd: since is int ? since : 0,
          lastShownAt: lastMs is int
              ? DateTime.fromMillisecondsSinceEpoch(lastMs)
              : null,
          now: now,
        );
    if (!show) return;
    final ads = _ads;
    final shown = await ads.showInterstitial();
    if (shown) {
      await box.putAll({
        gamesSinceKey: 0,
        lastShownKey: now.millisecondsSinceEpoch,
      });
    }
    ads.loadInterstitial();
  }

  /// Shows a rewarded ad; if the player earns the reward, adds [xp] bonus
  /// XP. Returns whether the reward was earned.
  Future<bool> watchForBonusXp(int xp) async {
    if (!state.rewardedReady || xp <= 0) return false;
    final ads = _ads;
    final earned = await ads.showRewarded();
    ads.loadRewarded();
    if (!earned || !ref.mounted) return false;
    ref.read(progressControllerProvider.notifier).addBonusXp(xp);
    unawaited(ref.read(progressSyncProvider.notifier).sync());
    return true;
  }

  Future<void> showPrivacyOptions() => _ads.showPrivacyOptions();
}

final adsControllerProvider = NotifierProvider<AdsController, AdsState>(
  AdsController.new,
);
