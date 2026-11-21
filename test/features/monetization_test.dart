import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/account/application/account_controller.dart';
import 'package:think_fast/features/account/domain/app_user.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/monetization/application/ads_controller.dart';
import 'package:think_fast/features/monetization/application/purchase_controller.dart';
import 'package:think_fast/features/monetization/data/ad_service.dart';
import 'package:think_fast/features/monetization/data/purchase_verifier.dart';
import 'package:think_fast/features/monetization/data/store_gateway.dart';
import 'package:think_fast/features/monetization/domain/interstitial_policy.dart';
import 'package:think_fast/features/monetization/domain/monetization_config.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';

import '../helpers/fake_monetization.dart';
import '../helpers/fake_online.dart';
import '../helpers/test_storage.dart';

void main() {
  group('InterstitialPolicy (every 3rd game, 3 min apart, not for new '
      'players)', () {
    const policy = InterstitialPolicy();
    final now = DateTime(2026, 11, 21, 12);

    bool show({
      bool removeAds = false,
      int lifetime = 10,
      int since = 3,
      DateTime? last,
    }) => policy.shouldShow(
      removeAds: removeAds,
      lifetimeGames: lifetime,
      gamesSinceLastAd: since,
      lastShownAt: last,
      now: now,
    );

    test('shows after 3 games', () {
      expect(show(), isTrue);
      expect(show(since: 2), isFalse);
    });

    test('never for Remove Ads owners', () {
      expect(show(removeAds: true, since: 50), isFalse);
    });

    test('never during a player\'s first 3 games', () {
      expect(show(lifetime: 3), isFalse);
      expect(show(lifetime: 4), isTrue);
    });

    test('at most once every 3 minutes', () {
      expect(show(last: now.subtract(const Duration(minutes: 2))), isFalse);
      expect(show(last: now.subtract(const Duration(minutes: 3))), isTrue);
    });
  });

  group('AdUnits', () {
    test('debug builds fall back to Google test ads', () {
      expect(
        AdUnits.forPlatform(TargetPlatform.android, release: false).rewarded,
        AdUnits.androidTest.rewarded,
      );
      expect(
        AdUnits.forPlatform(TargetPlatform.iOS, release: false).interstitial,
        AdUnits.iosTest.interstitial,
      );
    });

    test('release builds without real ids show no ads (never test ads)', () {
      final units = AdUnits.forPlatform(TargetPlatform.android, release: true);
      expect(units.isConfigured, isFalse);
    });
  });

  group('controllers', () {
    late Directory dir;
    late Box<dynamic> settingsBox;
    late Box<dynamic> statsBox;
    late FakeStoreGateway store;
    late FakePurchaseVerifier verifier;
    late FakeAdService ads;
    late FakeAuthRepository auth;
    var now = DateTime(2026, 11, 21, 12);

    setUp(() async {
      dir = await initTestHive();
      settingsBox = await openMemoryBox();
      statsBox = await openMemoryBox();
      store = FakeStoreGateway();
      verifier = FakePurchaseVerifier();
      ads = FakeAdService();
      auth = FakeAuthRepository(
        user: const AppUser(uid: 'player1', method: SignInMethod.guest),
      );
      now = DateTime(2026, 11, 21, 12);
    });
    tearDown(() => disposeTestHive(dir));

    ProviderContainer container({bool enabled = true}) {
      final c = ProviderContainer(
        overrides: [
          settingsBoxProvider.overrideWithValue(settingsBox),
          statsBoxProvider.overrideWithValue(statsBox),
          clockProvider.overrideWithValue(() => now),
          monetizationEnabledProvider.overrideWithValue(enabled),
          authRepositoryProvider.overrideWithValue(auth),
          if (enabled) ...[
            storeGatewayProvider.overrideWithValue(store),
            purchaseVerifierProvider.overrideWithValue(verifier),
            adServiceProvider.overrideWithValue(ads),
          ],
        ],
      );
      addTearDown(c.dispose);
      c
        ..listen(purchaseControllerProvider, (_, _) {})
        ..listen(adsControllerProvider, (_, _) {});
      return c;
    }

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<ProviderContainer> started({bool enabled = true}) async {
      final c = container(enabled: enabled);
      await c.read(purchaseControllerProvider.notifier).start();
      await c.read(adsControllerProvider.notifier).start();
      await settle();
      return c;
    }

    void playGames(ProviderContainer c, int count) {
      final repo = ProgressRepository(statsBox);
      for (var i = 0; i < count; i++) {
        repo.recordGame(mode: GameMode.classic, score: 100, xp: 10, day: now);
        c.read(adsControllerProvider.notifier).gameFinished();
      }
    }

    group('purchases', () {
      test('loads the price; buying, verifying and acknowledging', () async {
        final c = await started();
        expect(c.read(purchaseControllerProvider).price, r'$2.99');
        expect(c.read(purchaseControllerProvider).removeAds, isFalse);

        await c.read(purchaseControllerProvider.notifier).buyRemoveAds();
        expect(store.buys, 1);
        expect(c.read(purchaseControllerProvider).busy, isTrue);

        store.emit([FakeStoreGateway.purchase(StorePurchaseStatus.purchased)]);
        await settle();
        final state = c.read(purchaseControllerProvider);
        expect(state.removeAds, isTrue);
        expect(state.busy, isFalse);
        expect(state.message, 'Ads removed. Thank you!');
        expect(verifier.verified, hasLength(1));
        expect(store.completed, hasLength(1), reason: 'acknowledged');
        expect(EntitlementStore(settingsBox).removeAds, isTrue);
      });

      test(
        'nothing is granted or acknowledged until the server confirms',
        () async {
          verifier.outcome = VerifyOutcome.retry;
          final c = await started();
          store.emit([
            FakeStoreGateway.purchase(StorePurchaseStatus.purchased),
          ]);
          await settle();
          expect(c.read(purchaseControllerProvider).removeAds, isFalse);
          expect(store.completed, isEmpty);
          expect(
            c.read(purchaseControllerProvider).message,
            contains('next time you open the game online'),
          );
        },
      );

      test('a purchase the store rejects is refused', () async {
        verifier.outcome = VerifyOutcome.invalid;
        final c = await started();
        store.emit([FakeStoreGateway.purchase(StorePurchaseStatus.purchased)]);
        await settle();
        expect(c.read(purchaseControllerProvider).removeAds, isFalse);
        expect(store.completed, isEmpty);
        expect(
          c.read(purchaseControllerProvider).message,
          "This purchase couldn't be verified.",
        );
      });

      test('pending, cancelled and failed payments', () async {
        final c = await started();
        store.emit([FakeStoreGateway.purchase(StorePurchaseStatus.pending)]);
        await settle();
        expect(
          c.read(purchaseControllerProvider).message,
          startsWith('Payment pending'),
        );
        store.emit([FakeStoreGateway.purchase(StorePurchaseStatus.canceled)]);
        await settle();
        expect(c.read(purchaseControllerProvider).busy, isFalse);
        expect(c.read(purchaseControllerProvider).message, isNull);
        expect(c.read(purchaseControllerProvider).removeAds, isFalse);
      });

      test('restore brings back an earlier purchase', () async {
        final c = await started();
        store.owned = [FakeStoreGateway.purchase(StorePurchaseStatus.restored)];
        await c.read(purchaseControllerProvider.notifier).restore();
        await settle();
        expect(c.read(purchaseControllerProvider).removeAds, isTrue);
        expect(
          c.read(purchaseControllerProvider).message,
          'Purchase restored.',
        );
      });

      test('restore with nothing to restore says so', () async {
        final c = await started();
        await c.read(purchaseControllerProvider.notifier).restore();
        await settle();
        expect(
          c.read(purchaseControllerProvider).message,
          'No purchases to restore.',
        );
      });

      test('an account that already owns it gets it on this device', () async {
        verifier.accountsOwning.add('player1');
        final c = await started();
        expect(c.read(purchaseControllerProvider).removeAds, isTrue);
        expect(EntitlementStore(settingsBox).removeAds, isTrue);
      });

      test('ownership survives restarts offline', () async {
        await EntitlementStore(settingsBox).grantRemoveAds();
        store.available = false;
        final c = await started();
        expect(c.read(purchaseControllerProvider).removeAds, isTrue);
        expect(c.read(purchaseControllerProvider).storeAvailable, isFalse);
      });

      test('web and tests: no store, nothing for sale', () async {
        final c = await started(enabled: false);
        expect(c.read(storeGatewayProvider), isA<NoStoreGateway>());
        expect(c.read(adServiceProvider), isA<NoAdService>());
        expect(c.read(purchaseControllerProvider).storeAvailable, isFalse);
        expect(c.read(adsControllerProvider).ready, isFalse);
      });
    });

    group('ads', () {
      test(
        'interstitial after the 3rd game, then not again for 3 games',
        () async {
          final c = await started();
          final controller = c.read(adsControllerProvider.notifier);
          playGames(c, 4); // past the 3-game grace period
          await controller.maybeShowInterstitial();
          expect(ads.interstitialsShown, 1);

          now = now.add(const Duration(minutes: 10));
          playGames(c, 2);
          await controller.maybeShowInterstitial();
          expect(ads.interstitialsShown, 1, reason: 'only 2 games since');
          playGames(c, 1);
          await controller.maybeShowInterstitial();
          expect(ads.interstitialsShown, 2);
        },
      );

      test('no interstitials for new players', () async {
        final c = await started();
        playGames(c, 3);
        await c.read(adsControllerProvider.notifier).maybeShowInterstitial();
        expect(ads.interstitialsShown, 0);
      });

      test('no interstitials after Remove Ads', () async {
        await EntitlementStore(settingsBox).grantRemoveAds();
        final c = await started();
        playGames(c, 10);
        await c.read(adsControllerProvider.notifier).maybeShowInterstitial();
        expect(ads.interstitialsShown, 0);
        expect(ads.interstitialLoads, 0, reason: 'not even preloaded');
      });

      test('no ads without consent', () async {
        ads.consentGiven = false;
        final c = await started();
        playGames(c, 10);
        await c.read(adsControllerProvider.notifier).maybeShowInterstitial();
        expect(ads.interstitialsShown, 0);
        expect(c.read(adsControllerProvider).rewardedReady, isFalse);
      });

      test('the between-game counter persists across restarts', () async {
        final first = await started();
        playGames(first, 5);
        first.dispose();
        final second = await started();
        await second
            .read(adsControllerProvider.notifier)
            .maybeShowInterstitial();
        expect(ads.interstitialsShown, 1);
      });

      test('watching a rewarded ad doubles the game\'s XP', () async {
        final c = await started();
        ProgressRepository(statsBox)
            .recordGame(mode: GameMode.classic, score: 100, xp: 40, day: now);
        c.read(progressControllerProvider.notifier).refresh();
        expect(c.read(adsControllerProvider).rewardedReady, isTrue);

        final earned = await c
            .read(adsControllerProvider.notifier)
            .watchForBonusXp(40);
        expect(earned, isTrue);
        expect(c.read(progressControllerProvider).totalXp, 80);
        expect(ads.rewardedLoaded, isTrue, reason: 'next one preloaded');
      });

      test('closing the rewarded ad early gives nothing', () async {
        ads.rewardEarned = false;
        final c = await started();
        final earned = await c
            .read(adsControllerProvider.notifier)
            .watchForBonusXp(40);
        expect(earned, isFalse);
        expect(c.read(progressControllerProvider).totalXp, 0);
      });
    });
  });
}
