import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/app/router.dart';
import 'package:think_fast/app/think_fast_app.dart';
import 'package:think_fast/core/audio/sound_player.dart';
import 'package:think_fast/core/constants/app_info.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/game/domain/game_mode.dart';
import 'package:think_fast/features/game/domain/game_state.dart';
import 'package:think_fast/features/home/presentation/home_screen.dart';
import 'package:think_fast/features/monetization/application/ads_controller.dart';
import 'package:think_fast/features/monetization/application/purchase_controller.dart';
import 'package:think_fast/features/monetization/data/store_gateway.dart';
import 'package:think_fast/features/onboarding/data/onboarding_repository.dart';
import 'package:think_fast/features/progress/application/progress_controller.dart';
import 'package:think_fast/features/progress/data/progress_repository.dart';

import '../helpers/fake_monetization.dart';
import '../helpers/test_storage.dart';

void main() {
  late Directory dir;
  late Box<dynamic> settingsBox;
  late Box<dynamic> statsBox;
  late FakeStoreGateway store;
  late FakePurchaseVerifier verifier;
  late FakeAdService ads;
  final today = DateTime(2026, 11, 21, 12);

  setUp(() async {
    dir = await initTestHive();
    settingsBox = await openMemoryBox();
    statsBox = await openMemoryBox();
    await settingsBox.put(OnboardingRepository.doneKey, true);
    store = FakeStoreGateway();
    verifier = FakePurchaseVerifier();
    ads = FakeAdService();
  });
  tearDown(() => disposeTestHive(dir));

  Future<void> pumpApp(WidgetTester tester, {bool enabled = true}) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsBoxProvider.overrideWithValue(settingsBox),
          statsBoxProvider.overrideWithValue(statsBox),
          clockProvider.overrideWithValue(() => today),
          soundPlayerProvider.overrideWithValue(const SilentSoundPlayer()),
          monetizationEnabledProvider.overrideWithValue(enabled),
          if (enabled) ...[
            storeGatewayProvider.overrideWithValue(store),
            purchaseVerifierProvider.overrideWithValue(verifier),
            adServiceProvider.overrideWithValue(ads),
          ],
        ],
        child: const ThinkFastApp(),
      ),
    );
    await tester.pump(AppInfo.splashDuration);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('settings', () {
    testWidgets('shows the price; buying removes ads', (tester) async {
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      final buy = find.byKey(const Key('settings_remove_ads'));
      await tester.ensureVisible(buy);
      expect(find.text(r'Remove ads for $2.99'), findsOneWidget);

      await tester.tap(buy);
      // A progress bar runs while the store sheet is open.
      await tester.pump();
      expect(store.buys, 1);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      store.emit([FakeStoreGateway.purchase(StorePurchaseStatus.purchased)]);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings_ads_removed')), findsOneWidget);
      expect(find.byKey(const Key('settings_remove_ads')), findsNothing);
      expect(find.text('Ads removed. Thank you!'), findsOneWidget);
    });

    testWidgets('restore purchases is always offered', (tester) async {
      store.owned = [FakeStoreGateway.purchase(StorePurchaseStatus.restored)];
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tapVisible(
        tester,
        find.byKey(const Key('settings_restore_purchases')),
      );
      expect(find.byKey(const Key('settings_ads_removed')), findsOneWidget);
      expect(find.text('Purchase restored.'), findsOneWidget);
    });

    testWidgets('store unavailable: button disabled, explained', (
      tester,
    ) async {
      store.available = false;
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tester.ensureVisible(find.byKey(const Key('settings_remove_ads')));
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('settings_remove_ads')))
            .onPressed,
        isNull,
      );
      expect(
        find.text('The store is not available right now.'),
        findsOneWidget,
      );
    });

    testWidgets('ad privacy choices appear where consent applies', (
      tester,
    ) async {
      ads.privacyRequired = true;
      await pumpApp(tester);
      await tapVisible(tester, find.text('Settings'));
      await tester.ensureVisible(
        find.byKey(const Key('settings_privacy_options')),
      );
      expect(find.byKey(const Key('settings_privacy_options')), findsOneWidget);
    });

    testWidgets('web/offline: no Ads section at all', (tester) async {
      await pumpApp(tester, enabled: false);
      await tapVisible(tester, find.text('Settings'));
      expect(find.byKey(const Key('settings_remove_ads')), findsNothing);
      expect(find.text('ADS'), findsNothing);
    });
  });

  group('results screen', () {
    GameResult result({int xp = 40}) => GameResult(
      mode: GameMode.classic,
      score: 900,
      correctCount: 3,
      answeredCount: 6,
      bestStreak: 3,
      totalAnswerTime: const Duration(seconds: 12),
      previousBest: 2000,
      xpGained: xp,
      xpBefore: 0,
      startedAt: today,
    );

    Future<void> showResult(WidgetTester tester, GameResult r) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThinkFastApp)),
      );
      container.read(routerProvider).go(AppRoutes.results, extra: r);
      await tester.pumpAndSettle();
    }

    testWidgets('double XP: watch, reward, offer gone', (tester) async {
      await pumpApp(tester);
      await showResult(tester, result());
      final offer = find.byKey(const Key('results_double_xp'));
      expect(offer, findsOneWidget);
      expect(find.text('Watch an ad: double XP (+40)'), findsOneWidget);

      await tapVisible(tester, offer);
      expect(ads.rewardedShown, 1);
      expect(find.byKey(const Key('results_double_xp_done')), findsOneWidget);
      expect(find.byKey(const Key('results_double_xp')), findsNothing);
      expect(ProgressRepository(statsBox).totalXp, 40);
    });

    testWidgets('no offer when no ad is ready', (tester) async {
      ads.consentGiven = false;
      await pumpApp(tester);
      await showResult(tester, result());
      expect(find.byKey(const Key('results_double_xp')), findsNothing);
    });

    testWidgets('leaving after the 3rd game shows an ad, then goes home', (
      tester,
    ) async {
      final repo = ProgressRepository(statsBox);
      for (var i = 0; i < 4; i++) {
        repo.recordGame(mode: GameMode.classic, score: 1, xp: 1, day: today);
      }
      await settingsBox.put(AdsController.gamesSinceKey, 3);
      await pumpApp(tester);
      await showResult(tester, result());
      await tapVisible(tester, find.text('Home'));
      expect(ads.interstitialsShown, 1);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(settingsBox.get(AdsController.gamesSinceKey), 0);
    });

    testWidgets('Remove Ads owners go straight home', (tester) async {
      await EntitlementStore(settingsBox).grantRemoveAds();
      final repo = ProgressRepository(statsBox);
      for (var i = 0; i < 6; i++) {
        repo.recordGame(mode: GameMode.classic, score: 1, xp: 1, day: today);
      }
      await settingsBox.put(AdsController.gamesSinceKey, 6);
      await pumpApp(tester);
      await showResult(tester, result());
      await tapVisible(tester, find.text('Home'));
      expect(ads.interstitialsShown, 0);
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
}
