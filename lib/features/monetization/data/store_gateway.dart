import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// A product as the store sells it in the player's country.
class StoreProduct {
  const StoreProduct({required this.id, required this.price});

  final String id;

  /// Localised price, e.g. "$2.99" or "2,99 €".
  final String price;
}

enum StorePurchaseStatus { pending, purchased, restored, canceled, error }

/// A purchase update from the store.
class StorePurchase {
  const StorePurchase({
    required this.productId,
    required this.status,
    this.platform = 'android',
    this.token,
    this.transactionId,
    this.errorMessage,
    this.needsCompletion = false,
    this.raw,
  });

  final String productId;
  final StorePurchaseStatus status;

  /// 'android' or 'ios': which store's server checks it.
  final String platform;

  /// Google Play purchase token (Android).
  final String? token;

  /// App Store transaction id (iOS).
  final String? transactionId;
  final String? errorMessage;

  /// The store waits for [StoreGateway.complete] (acknowledgement). Google
  /// Play refunds purchases not acknowledged within 3 days.
  final bool needsCompletion;

  /// The plugin's own object, needed to complete the purchase.
  final Object? raw;
}

/// Google Play Billing / App Store, behind one small interface.
abstract interface class StoreGateway {
  Stream<List<StorePurchase>> get purchases;

  Future<bool> isAvailable();

  Future<StoreProduct?> loadProduct(String id);

  /// Starts the store's purchase sheet; the result arrives on [purchases].
  Future<void> buyNonConsumable(String productId);

  /// Like [buyNonConsumable], for products bought again and again (coin
  /// packs). Never consumed automatically: see [complete].
  Future<void> buyConsumable(String productId);

  /// Re-delivers earlier purchases on [purchases] (as restored).
  Future<void> restore();

  /// Finishes [purchase] once it has been granted. With [consume] (coin
  /// packs) Google Play consumes it so it can be bought again.
  Future<void> complete(StorePurchase purchase, {bool consume = false});
}

/// No store: web, desktop, tests.
class NoStoreGateway implements StoreGateway {
  const NoStoreGateway();

  @override
  Stream<List<StorePurchase>> get purchases => const Stream.empty();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<StoreProduct?> loadProduct(String id) async => null;

  @override
  Future<void> buyNonConsumable(String productId) async {}

  @override
  Future<void> buyConsumable(String productId) async {}

  @override
  Future<void> restore() async {}

  @override
  Future<void> complete(StorePurchase purchase, {bool consume = false}) async {}
}

/// The `in_app_purchase` plugin (Play Billing on Android, StoreKit on iOS).
class InAppPurchaseGateway implements StoreGateway {
  InAppPurchaseGateway([InAppPurchase? iap])
    : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;
  final Map<String, ProductDetails> _products = {};

  String get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Stream<List<StorePurchase>> get purchases =>
      _iap.purchaseStream.map((list) => [for (final p in list) _convert(p)]);

  StorePurchase _convert(PurchaseDetails p) => StorePurchase(
    productId: p.productID,
    platform: _platform,
    status: switch (p.status) {
      PurchaseStatus.pending => StorePurchaseStatus.pending,
      PurchaseStatus.purchased => StorePurchaseStatus.purchased,
      PurchaseStatus.restored => StorePurchaseStatus.restored,
      PurchaseStatus.canceled => StorePurchaseStatus.canceled,
      PurchaseStatus.error => StorePurchaseStatus.error,
    },
    token: _platform == 'android'
        ? p.verificationData.serverVerificationData
        : null,
    transactionId: _platform == 'ios' ? p.purchaseID : null,
    errorMessage: p.error?.message,
    needsCompletion: p.pendingCompletePurchase,
    raw: p,
  );

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<StoreProduct?> loadProduct(String id) async {
    final response = await _iap.queryProductDetails({id});
    if (response.error != null) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: 'Store: product query failed: ${response.error!.message}',
          library: 'purchases',
          silent: true,
        ),
      );
    }
    for (final details in response.productDetails) {
      if (details.id == id) {
        _products[id] = details;
        return StoreProduct(id: id, price: details.price);
      }
    }
    return null;
  }

  PurchaseParam _param(String productId) {
    final details = _products[productId];
    if (details == null) {
      throw StateError('Product $productId has not been loaded.');
    }
    return PurchaseParam(productDetails: details);
  }

  @override
  Future<void> buyNonConsumable(String productId) =>
      _iap.buyNonConsumable(purchaseParam: _param(productId));

  @override
  Future<void> buyConsumable(String productId) => _iap.buyConsumable(
    purchaseParam: _param(productId),
    // Android: consume only after the server has credited the coins, so a
    // pack is never lost. (StoreKit finishes it in [complete].)
    autoConsume: defaultTargetPlatform != TargetPlatform.android,
  );

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  Future<void> complete(StorePurchase purchase, {bool consume = false}) async {
    final raw = purchase.raw;
    if (raw is! PurchaseDetails) return;
    if (consume && defaultTargetPlatform == TargetPlatform.android) {
      // Consuming also acknowledges the purchase.
      final android = _iap
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final result = await android.consumePurchase(raw);
      if (result.responseCode != BillingResponse.ok) {
        throw StateError('Consume failed: ${result.debugMessage}');
      }
      return;
    }
    if (raw.pendingCompletePurchase) await _iap.completePurchase(raw);
  }
}
