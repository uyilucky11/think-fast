import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'store_gateway.dart';

/// What the server said about a purchase.
enum VerifyOutcome {
  /// Genuine: grant it and complete the purchase.
  valid,

  /// The store says it isn't a real (or is a refunded) purchase.
  invalid,

  /// Couldn't check right now (offline, signed out); try again later.
  retry,
}

/// Confirms purchases with Google Play / Apple on a trusted server, so a
/// tampered client can't unlock products.
abstract interface class PurchaseVerifier {
  Future<VerifyOutcome> verify(StorePurchase purchase);

  /// Whether [uid]'s account already owns Remove Ads (bought on another
  /// device, or before reinstalling).
  Future<bool> ownsRemoveAds(String uid);
}

/// The `verifyPurchase` Cloud Function; entitlements are stored server-side
/// in `entitlements/{uid}` (clients can read their own, never write).
class FirebasePurchaseVerifier implements PurchaseVerifier {
  FirebasePurchaseVerifier({
    required this._functions,
    required this._firestore,
  });

  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;

  @override
  Future<VerifyOutcome> verify(StorePurchase purchase) async {
    try {
      final result = await _functions
          .httpsCallable(
            'verifyPurchase',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
          )
          .call<Map<String, dynamic>>({
            'platform': purchase.platform,
            'productId': purchase.productId,
            'token': ?purchase.token,
            'transactionId': ?purchase.transactionId,
          });
      return result.data['valid'] == true
          ? VerifyOutcome.valid
          : VerifyOutcome.invalid;
    } on FirebaseFunctionsException catch (e) {
      return switch (e.code) {
        'invalid-argument' ||
        'permission-denied' ||
        'not-found' => VerifyOutcome.invalid,
        _ => VerifyOutcome.retry,
      };
    }
  }

  @override
  Future<bool> ownsRemoveAds(String uid) async {
    final doc = await _firestore.collection('entitlements').doc(uid).get();
    return doc.data()?['removeAds'] == true;
  }
}

/// Builds without a server (no Firebase settings) can only trust the
/// store's own answer on the device.
class StoreTrustingVerifier implements PurchaseVerifier {
  const StoreTrustingVerifier();

  @override
  Future<VerifyOutcome> verify(StorePurchase purchase) async =>
      VerifyOutcome.valid;

  @override
  Future<bool> ownsRemoveAds(String uid) async => false;
}
