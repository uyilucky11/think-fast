import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive_ce.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/storage/local_storage.dart';
import '../../account/application/account_controller.dart';
import '../data/wallet_repository.dart';
import '../domain/power_up.dart';
import '../domain/wallet.dart';

final walletRepositoryProvider = Provider<WalletRepository>(
  (ref) => ref.watch(firebaseReadyProvider)
      ? FirebaseWalletRepository(
          FirebaseFunctions.instanceFor(region: functionsRegion),
        )
      : LocalWalletRepository(ref.watch(settingsBoxProvider)),
);

/// The wallet as last seen from the server, and power-ups used since then
/// that the server hasn't heard about yet, so they work offline.
class WalletCache {
  WalletCache(this._box);

  static const String walletKey = 'wallet_cache';
  static const String pendingKey = 'wallet_pending_uses';

  final Box<dynamic> _box;

  Wallet readWallet() {
    final raw = _box.get(walletKey);
    if (raw is! String) return const Wallet();
    try {
      return Wallet.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } on Object {
      return const Wallet();
    }
  }

  Future<void> writeWallet(Wallet wallet) =>
      _box.put(walletKey, jsonEncode(wallet.toJson()));

  /// Game id → running total of power-ups that game used.
  Map<String, Map<PowerUp, int>> readPending() {
    final raw = _box.get(pendingKey);
    if (raw is! String) return {};
    try {
      final json = (jsonDecode(raw) as Map).cast<String, Object?>();
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: Wallet.fromJson({'items': value}).items,
      };
    } on Object {
      return {};
    }
  }

  Future<void> writePending(Map<String, Map<PowerUp, int>> pending) =>
      pending.isEmpty
      ? _box.delete(pendingKey)
      : _box.put(
          pendingKey,
          jsonEncode({
            for (final MapEntry(:key, :value) in pending.entries)
              key: Wallet(items: value).toJson()['items'],
          }),
        );
}

final walletCacheProvider = Provider<WalletCache>(
  (ref) => WalletCache(ref.watch(settingsBoxProvider)),
);

class WalletState {
  const WalletState({required this.wallet, this.busy = false, this.message});

  /// What the player can use right now.
  final Wallet wallet;
  final bool busy;

  /// Latest news for the shop screen.
  final String? message;
}

/// The player's coins and power-ups. Power-ups are taken from the device's
/// copy at once (so they work offline) and reported to the server, which
/// owns the real wallet, as soon as it can be reached.
class WalletController extends Notifier<WalletState> {
  bool _syncing = false;

  /// Games still being played. Their power-up use is sent once they end,
  /// so the server always gets a game's final total.
  final Set<String> _activeGames = {};

  WalletCache get _cache => ref.read(walletCacheProvider);

  @override
  WalletState build() {
    ref.listen(currentUserProvider.select((user) => user?.uid), (
      previous,
      uid,
    ) {
      if (uid != null && uid != previous) unawaited(refresh());
    });
    // Already signed in (or an offline build, whose wallet is on this
    // device): load it once built.
    if (ref.read(currentUserProvider) != null ||
        ref.read(walletRepositoryProvider) is LocalWalletRepository) {
      Future.microtask(() async {
        if (ref.mounted) await refresh();
      });
    }
    final cache = ref.watch(walletCacheProvider);
    return WalletState(wallet: _available(cache));
  }

  static Wallet _available(WalletCache cache) {
    var wallet = cache.readWallet();
    for (final uses in cache.readPending().values) {
      wallet = wallet.minus(uses);
    }
    return wallet;
  }

  void _publish({bool? busy, String? Function()? message}) {
    if (!ref.mounted) return;
    state = WalletState(
      wallet: _available(_cache),
      busy: busy ?? state.busy,
      message: message != null ? message() : state.message,
    );
  }

  /// Takes one [powerUp] for game [gameId]. False if none is left.
  ///
  /// Taken from the device's copy at once; sent to the server after
  /// [endGame].
  Future<bool> use(String gameId, PowerUp powerUp) async {
    if (state.wallet.count(powerUp) <= 0) return false;
    _activeGames.add(gameId);
    final cache = _cache;
    final pending = cache.readPending();
    final uses = {...?pending[gameId]};
    uses[powerUp] = (uses[powerUp] ?? 0) + 1;
    pending[gameId] = uses;
    // Update the shown wallet before the write finishes, so a second tap
    // right away sees the new count.
    final write = cache.writePending(pending);
    state = WalletState(
      wallet: state.wallet.minus({powerUp: 1}),
      busy: state.busy,
      message: state.message,
    );
    await write;
    return true;
  }

  /// Game [gameId] is over (or was left): its power-up use can be sent.
  void endGame(String gameId) {
    if (_activeGames.remove(gameId)) unawaited(sync());
  }

  /// Sends the power-up use of finished games to the server. Stops while
  /// offline.
  Future<void> sync() async {
    if (_syncing || !ref.mounted) return;
    _syncing = true;
    try {
      final repository = ref.read(walletRepositoryProvider);
      final cache = _cache;
      for (final MapEntry(key: gameId, value: uses)
          in cache.readPending().entries.toList()) {
        if (_activeGames.contains(gameId)) continue;
        final SpendResult result;
        try {
          result = await repository.spend(gameId, uses);
        } on WalletUnavailable {
          break;
        }
        if (!result.accepted) {
          _report('The server refused power-ups used in game $gameId.');
        }
        // Either way the server's wallet is the truth from now on.
        await cache.writeWallet(result.wallet);
        await cache.writePending(cache.readPending()..remove(gameId));
        if (!ref.mounted) return;
      }
      _publish();
    } on Object catch (error, stack) {
      _report(error, stack);
    } finally {
      _syncing = false;
    }
  }

  /// Reports pending use, then reloads the wallet from the server.
  Future<void> refresh() async {
    await sync();
    if (!ref.mounted) return;
    final cache = _cache;
    // Still offline, or a game is being played: keep the device's copy.
    if (cache.readPending().isNotEmpty) return;
    try {
      final wallet = await ref.read(walletRepositoryProvider).fetch();
      if (cache.readPending().isNotEmpty) return; // a game started meanwhile
      await cache.writeWallet(wallet);
      _publish();
    } on WalletUnavailable {
      // Offline: keep the saved copy.
    } on Object catch (error, stack) {
      _report(error, stack);
    }
  }

  /// Buys [quantity] × [powerUp] with coins. Needs the server.
  Future<bool> buy(PowerUp powerUp, {int quantity = 1}) async {
    if (state.busy) return false;
    if (state.wallet.coins < powerUp.price * quantity) {
      _publish(message: () => 'Not enough coins.');
      return false;
    }
    _publish(busy: true, message: () => null);
    try {
      await sync();
      final wallet = await ref
          .read(walletRepositoryProvider)
          .buy(powerUp, quantity);
      // Power-ups used in a game still running aren't in it yet; the
      // device's copy keeps them as pending, so nothing is counted twice.
      await _cache.writeWallet(wallet);
      _publish(busy: false, message: () => '${powerUp.label} added.');
      return true;
    } on NotEnoughCoins {
      unawaited(refresh());
      _publish(busy: false, message: () => 'Not enough coins.');
    } on WalletUnavailable {
      _publish(
        busy: false,
        message: () => "Couldn't reach the shop. Check your connection.",
      );
    } on Object catch (error, stack) {
      _report(error, stack);
      _publish(busy: false, message: () => 'Something went wrong.');
    }
    return false;
  }

  /// A coin pack purchase was confirmed: shows the new balance.
  Future<void> credited(CoinPack pack) async {
    try {
      await _cache.writeWallet(
        await ref.read(walletRepositoryProvider).credit(pack),
      );
      _publish(message: () => '${pack.coins} coins added. Thank you!');
    } on WalletUnavailable {
      _publish(
        message: () => 'Coins added. They will show once you are online.',
      );
    }
  }

  static void _report(Object error, [StackTrace? stack]) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'wallet',
          silent: true,
        ),
      );
}

final walletControllerProvider =
    NotifierProvider<WalletController, WalletState>(WalletController.new);
