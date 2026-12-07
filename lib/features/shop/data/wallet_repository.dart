import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:hive_ce/hive_ce.dart';

import '../domain/power_up.dart';
import '../domain/wallet.dart';

/// Couldn't reach the server (offline, signed out): try again later.
class WalletUnavailable implements Exception {
  const WalletUnavailable(this.reason);

  final String reason;

  @override
  String toString() => 'WalletUnavailable: $reason';
}

/// The player can't afford it.
class NotEnoughCoins implements Exception {
  const NotEnoughCoins();
}

/// The server's answer to a game's power-up spending.
class SpendResult {
  const SpendResult({required this.accepted, required this.wallet});

  /// False when the wallet didn't hold the items (they were spent already,
  /// e.g. on another device).
  final bool accepted;

  /// The wallet after the spend.
  final Wallet wallet;
}

/// Where the player's coins and power-ups really live.
abstract interface class WalletRepository {
  /// The current wallet. The first call for a new account grants
  /// [Wallet.starter].
  Future<Wallet> fetch();

  /// Records that game [gameId] has used [uses] so far (a running total, so
  /// sending it again is harmless) and takes what is new from the wallet.
  Future<SpendResult> spend(String gameId, Map<PowerUp, int> uses);

  /// Exchanges coins for [quantity] × [powerUp]. Throws [NotEnoughCoins].
  Future<Wallet> buy(PowerUp powerUp, int quantity);

  /// Called once a coin pack purchase is confirmed.
  Future<Wallet> credit(CoinPack pack);
}

Map<String, int> _usesJson(Map<PowerUp, int> uses) => {
  for (final MapEntry(:key, :value) in uses.entries)
    if (value > 0) key.id: value,
};

/// The wallet in `wallets/{uid}`, changed only by Cloud Functions
/// (functions/src/wallet.ts) so a tampered app can't mint coins.
class FirebaseWalletRepository implements WalletRepository {
  FirebaseWalletRepository(this._functions);

  final FirebaseFunctions _functions;

  Future<Map<String, Object?>> _call(String name, [Object? data]) async {
    try {
      final result = await _functions
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
          )
          .call<Map<String, dynamic>>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'failed-precondition' && e.details == 'not-enough-coins') {
        throw const NotEnoughCoins();
      }
      throw WalletUnavailable('$name: ${e.code}');
    }
  }

  static Wallet _wallet(Map<String, Object?> data) =>
      Wallet.fromJson((data['wallet'] as Map).cast<String, Object?>());

  @override
  Future<Wallet> fetch() async => _wallet(await _call('getWallet'));

  @override
  Future<SpendResult> spend(String gameId, Map<PowerUp, int> uses) async {
    final data = await _call('spendItems', {
      'gameId': gameId,
      'uses': _usesJson(uses),
    });
    return SpendResult(
      accepted: data['accepted'] == true,
      wallet: _wallet(data),
    );
  }

  @override
  Future<Wallet> buy(PowerUp powerUp, int quantity) async => _wallet(
    await _call('buyItems', {'item': powerUp.id, 'quantity': quantity}),
  );

  /// `verifyPurchase` already added the coins on the server.
  @override
  Future<Wallet> credit(CoinPack pack) => fetch();
}

/// Builds without a server (no Firebase settings): the wallet lives on the
/// device only. Follows the same rules as the server.
class LocalWalletRepository implements WalletRepository {
  LocalWalletRepository(this._box);

  static const String walletKey = 'wallet_local';
  static const String usesKey = 'wallet_local_uses';

  final Box<dynamic> _box;

  Wallet _read() {
    final raw = _box.get(walletKey);
    // A new player starts with the gift, as on the server.
    if (raw is! String) return Wallet.starter;
    return Wallet.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
  }

  Future<Wallet> _write(Wallet wallet) async {
    await _box.put(walletKey, jsonEncode(wallet.toJson()));
    return wallet;
  }

  @override
  Future<Wallet> fetch() async => _read();

  @override
  Future<SpendResult> spend(String gameId, Map<PowerUp, int> uses) async {
    final raw = _box.get(usesKey);
    final recorded = raw is String
        ? (jsonDecode(raw) as Map).cast<String, Object?>()
        : <String, Object?>{};
    final before = Wallet.fromJson({
      'items': recorded[gameId] ?? const <String, Object?>{},
    });
    final extra = {
      for (final p in PowerUp.values)
        if ((uses[p] ?? 0) > before.count(p))
          p: (uses[p] ?? 0) - before.count(p),
    };
    final wallet = _read();
    if (extra.entries.any((e) => wallet.count(e.key) < e.value)) {
      return SpendResult(accepted: false, wallet: wallet);
    }
    recorded[gameId] = _usesJson(uses);
    await _box.put(usesKey, jsonEncode(recorded));
    return SpendResult(
      accepted: true,
      wallet: await _write(wallet.minus(extra)),
    );
  }

  @override
  Future<Wallet> buy(PowerUp powerUp, int quantity) async {
    final bought = _read().buy(powerUp, quantity);
    if (bought == null) throw const NotEnoughCoins();
    return _write(bought);
  }

  @override
  Future<Wallet> credit(CoinPack pack) => _write(_read().addCoins(pack.coins));
}
