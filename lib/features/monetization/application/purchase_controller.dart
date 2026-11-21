import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/storage/local_storage.dart';
import '../../account/application/account_controller.dart';
import '../data/purchase_verifier.dart';
import '../data/store_gateway.dart';
import '../domain/monetization_config.dart';

/// Whether this build shows ads and sells products: Android and iOS only.
/// Overridden in `main`; false on web, desktop and in tests.
final monetizationEnabledProvider = Provider<bool>((ref) => false);

final storeGatewayProvider = Provider<StoreGateway>(
  (ref) => ref.watch(monetizationEnabledProvider)
      ? InAppPurchaseGateway()
      : const NoStoreGateway(),
);

final purchaseVerifierProvider = Provider<PurchaseVerifier>(
  (ref) => ref.watch(firebaseReadyProvider)
      ? FirebasePurchaseVerifier(
          functions: FirebaseFunctions.instanceFor(region: functionsRegion),
          firestore: FirebaseFirestore.instance,
        )
      : const StoreTrustingVerifier(),
);

/// Remembers on the device that Remove Ads is owned, so it works offline.
class EntitlementStore {
  EntitlementStore(this._box);

  static const String removeAdsKey = 'entitlement_remove_ads';

  final Box<dynamic> _box;

  bool get removeAds => _box.get(removeAdsKey) == true;

  Future<void> grantRemoveAds() => _box.put(removeAdsKey, true);
}

final entitlementStoreProvider = Provider<EntitlementStore>(
  (ref) => EntitlementStore(ref.watch(settingsBoxProvider)),
);

class PurchaseState {
  const PurchaseState({
    this.storeAvailable = false,
    this.price,
    this.removeAds = false,
    this.busy = false,
    this.message,
  });

  final bool storeAvailable;

  /// Localised price of Remove Ads; null until the store answers.
  final String? price;
  final bool removeAds;
  final bool busy;

  /// Latest news for the player (thank-you, pending, failure).
  final String? message;

  PurchaseState copyWith({
    bool? storeAvailable,
    String? Function()? price,
    bool? removeAds,
    bool? busy,
    String? Function()? message,
  }) => PurchaseState(
    storeAvailable: storeAvailable ?? this.storeAvailable,
    price: price != null ? price() : this.price,
    removeAds: removeAds ?? this.removeAds,
    busy: busy ?? this.busy,
    message: message != null ? message() : this.message,
  );
}

/// Sells Remove Ads and keeps its ownership in step with the stores and the
/// player's account. A purchase is only granted (and acknowledged) once the
/// server has confirmed it with Google or Apple.
class PurchaseController extends Notifier<PurchaseState> {
  StreamSubscription<List<StorePurchase>>? _subscription;

  @override
  PurchaseState build() {
    final owned = ref.watch(entitlementStoreProvider).removeAds;
    ref.onDispose(() => _subscription?.cancel());
    // Bought on another device or before a reinstall: the account knows.
    ref.listen(currentUserProvider.select((user) => user?.uid), (_, uid) {
      if (uid != null) unawaited(_checkAccount(uid));
    });
    return PurchaseState(removeAds: owned);
  }

  StoreGateway get _store => ref.read(storeGatewayProvider);

  /// Connects to the store. Called once at start-up.
  Future<void> start() async {
    if (!ref.read(monetizationEnabledProvider)) return;
    _subscription ??= _store.purchases.listen(
      (purchases) => unawaited(_handle(purchases)),
      onError: (Object error, StackTrace stack) => _report(error, stack),
    );
    try {
      final available = await _store.isAvailable();
      if (!ref.mounted) return;
      state = state.copyWith(storeAvailable: available);
      if (!available) return;
      final product = await _store.loadProduct(Products.removeAds);
      if (!ref.mounted) return;
      state = state.copyWith(price: () => product?.price);
      // Google Play doesn't re-send unacknowledged purchases by itself;
      // a silent restore picks them up so none is refunded unnoticed.
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _store.restore();
      }
    } on Object catch (error, stack) {
      _report(error, stack);
    }
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid != null) await _checkAccount(uid);
  }

  Future<void> buyRemoveAds() async {
    if (state.busy || state.removeAds || state.price == null) return;
    state = state.copyWith(busy: true, message: () => null);
    try {
      await _store.buyNonConsumable(Products.removeAds);
    } on Object catch (error, stack) {
      _report(error, stack);
      state = state.copyWith(
        busy: false,
        message: () => "Couldn't open the store. Please try again.",
      );
    }
  }

  /// Required by the App Store: brings back purchases on a new device.
  Future<void> restore() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, message: () => null);
    try {
      await _store.restore();
      final uid = ref.read(currentUserProvider)?.uid;
      if (uid != null) await _checkAccount(uid);
      if (ref.mounted && state.busy) {
        state = state.copyWith(
          busy: false,
          message: () => state.removeAds
              ? 'Purchase restored.'
              : 'No purchases to restore.',
        );
      }
    } on Object catch (error, stack) {
      _report(error, stack);
      state = state.copyWith(
        busy: false,
        message: () => "Couldn't reach the store. Please try again.",
      );
    }
  }

  Future<void> _handle(List<StorePurchase> purchases) async {
    for (final purchase in purchases) {
      if (purchase.productId != Products.removeAds) continue;
      switch (purchase.status) {
        case StorePurchaseStatus.pending:
          state = state.copyWith(
            busy: true,
            message: () =>
                'Payment pending. Ads will be removed once it '
                'goes through.',
          );
        case StorePurchaseStatus.canceled:
          state = state.copyWith(busy: false, message: () => null);
        case StorePurchaseStatus.error:
          state = state.copyWith(
            busy: false,
            message: () => purchase.errorMessage ?? 'The purchase failed.',
          );
        case StorePurchaseStatus.purchased:
        case StorePurchaseStatus.restored:
          await _verifyAndGrant(purchase);
      }
      if (!ref.mounted) return;
    }
  }

  Future<void> _verifyAndGrant(StorePurchase purchase) async {
    // Already owned and nothing to acknowledge: no need to ask again.
    if (state.removeAds && !purchase.needsCompletion) {
      state = state.copyWith(busy: false);
      return;
    }
    final VerifyOutcome outcome;
    try {
      outcome = await ref.read(purchaseVerifierProvider).verify(purchase);
    } on Object catch (error, stack) {
      _report(error, stack);
      state = state.copyWith(
        busy: false,
        message: () =>
            "Couldn't confirm the purchase yet. It will be "
            'finished next time you open the game online.',
      );
      return;
    }
    if (!ref.mounted) return;
    switch (outcome) {
      case VerifyOutcome.valid:
        await ref.read(entitlementStoreProvider).grantRemoveAds();
        await _store.complete(purchase);
        if (!ref.mounted) return;
        final restored = purchase.status == StorePurchaseStatus.restored;
        state = state.copyWith(
          removeAds: true,
          busy: false,
          message: () =>
              restored ? 'Purchase restored.' : 'Ads removed. Thank you!',
        );
      case VerifyOutcome.invalid:
        state = state.copyWith(
          busy: false,
          message: () => "This purchase couldn't be verified.",
        );
      case VerifyOutcome.retry:
        state = state.copyWith(
          busy: false,
          message: () =>
              "Couldn't confirm the purchase yet. It will be "
              'finished next time you open the game online.',
        );
    }
  }

  Future<void> _checkAccount(String uid) async {
    if (state.removeAds) return;
    try {
      final owned = await ref.read(purchaseVerifierProvider).ownsRemoveAds(uid);
      if (!owned || !ref.mounted) return;
      await ref.read(entitlementStoreProvider).grantRemoveAds();
      if (ref.mounted) state = state.copyWith(removeAds: true);
    } on Object catch (error, stack) {
      _report(error, stack);
    }
  }

  static void _report(Object error, StackTrace stack) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'purchases',
          silent: true,
        ),
      );
}

final purchaseControllerProvider =
    NotifierProvider<PurchaseController, PurchaseState>(PurchaseController.new);
