import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:think_fast/features/monetization/data/ad_service.dart';
import 'package:think_fast/features/monetization/data/purchase_verifier.dart';
import 'package:think_fast/features/monetization/data/store_gateway.dart';
import 'package:think_fast/features/monetization/domain/monetization_config.dart';

/// A store that sells Remove Ads; purchases complete when the test says.
class FakeStoreGateway implements StoreGateway {
  final StreamController<List<StorePurchase>> _purchases =
      StreamController.broadcast();
  bool available = true;
  String? price = r'$2.99';
  int buys = 0;
  int restores = 0;
  final List<StorePurchase> completed = [];

  /// Coin packs whose purchase sheet was opened.
  final List<String> consumableBuys = [];

  /// Purchases completed with `consume: true`.
  final List<StorePurchase> consumed = [];

  /// What [restore] re-delivers.
  List<StorePurchase> owned = [];

  void emit(List<StorePurchase> purchases) => _purchases.add(purchases);

  static StorePurchase purchase(
    StorePurchaseStatus status, {
    bool needsCompletion = true,
    String productId = Products.removeAds,
  }) => StorePurchase(
    productId: productId,
    status: status,
    token: 'play-token-123456',
    needsCompletion: needsCompletion,
  );

  @override
  Stream<List<StorePurchase>> get purchases => _purchases.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<StoreProduct?> loadProduct(String id) async =>
      price == null ? null : StoreProduct(id: id, price: price!);

  @override
  Future<void> buyNonConsumable(String productId) async => buys++;

  @override
  Future<void> buyConsumable(String productId) async =>
      consumableBuys.add(productId);

  @override
  Future<void> restore() async {
    restores++;
    if (owned.isNotEmpty) emit(owned);
  }

  @override
  Future<void> complete(StorePurchase purchase, {bool consume = false}) async {
    completed.add(purchase);
    if (consume) consumed.add(purchase);
  }
}

class FakePurchaseVerifier implements PurchaseVerifier {
  VerifyOutcome outcome = VerifyOutcome.valid;
  final List<StorePurchase> verified = [];
  final Set<String> accountsOwning = {};

  @override
  Future<VerifyOutcome> verify(StorePurchase purchase) async {
    verified.add(purchase);
    return outcome;
  }

  @override
  Future<bool> ownsRemoveAds(String uid) async => accountsOwning.contains(uid);
}

/// Ads that "show" instantly.
class FakeAdService implements AdService {
  bool consentGiven = true;
  bool privacyRequired = false;
  bool interstitialLoaded = false;
  bool rewardedLoaded = false;
  bool rewardEarned = true;
  int interstitialsShown = 0;
  int rewardedShown = 0;
  int interstitialLoads = 0;
  VoidCallback? _listener;

  @override
  Future<bool> initialize() async => consentGiven;

  @override
  Future<bool> privacyOptionsRequired() async => privacyRequired;

  @override
  Future<void> showPrivacyOptions() async {}

  @override
  void loadInterstitial() {
    interstitialLoads++;
    interstitialLoaded = true;
  }

  @override
  Future<bool> showInterstitial() async {
    if (!interstitialLoaded) return false;
    interstitialLoaded = false;
    interstitialsShown++;
    return true;
  }

  @override
  bool get rewardedReady => rewardedLoaded;

  @override
  set onRewardedReadyChanged(VoidCallback? listener) => _listener = listener;

  @override
  void loadRewarded() {
    rewardedLoaded = true;
    _listener?.call();
  }

  @override
  Future<bool> showRewarded() async {
    if (!rewardedLoaded) return false;
    rewardedLoaded = false;
    rewardedShown++;
    _listener?.call();
    return rewardEarned;
  }
}
