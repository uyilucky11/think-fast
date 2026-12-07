import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:think_fast/core/storage/local_storage.dart';
import 'package:think_fast/features/account/application/account_controller.dart';
import 'package:think_fast/features/account/domain/app_user.dart';
import 'package:think_fast/features/monetization/application/purchase_controller.dart';
import 'package:think_fast/features/monetization/data/purchase_verifier.dart';
import 'package:think_fast/features/monetization/data/store_gateway.dart';
import 'package:think_fast/features/shop/application/wallet_controller.dart';
import 'package:think_fast/features/shop/data/wallet_repository.dart';
import 'package:think_fast/features/shop/domain/power_up.dart';
import 'package:think_fast/features/shop/domain/wallet.dart';

import '../../helpers/fake_monetization.dart';
import '../../helpers/fake_online.dart';
import '../../helpers/test_storage.dart';

/// A "server" with the server's rules (the offline repository, in its own
/// box), which can be taken offline.
class FakeWalletServer implements WalletRepository {
  FakeWalletServer(Box<dynamic> box) : _server = LocalWalletRepository(box);

  final LocalWalletRepository _server;
  bool online = true;
  final List<(String, Map<PowerUp, int>)> spends = [];

  void _check() {
    if (!online) throw const WalletUnavailable('offline');
  }

  @override
  Future<Wallet> fetch() async {
    _check();
    return _server.fetch();
  }

  @override
  Future<SpendResult> spend(String gameId, Map<PowerUp, int> uses) async {
    _check();
    spends.add((gameId, uses));
    return _server.spend(gameId, uses);
  }

  @override
  Future<Wallet> buy(PowerUp powerUp, int quantity) async {
    _check();
    return _server.buy(powerUp, quantity);
  }

  @override
  Future<Wallet> credit(CoinPack pack) async {
    _check();
    return _server.credit(pack);
  }
}

void main() {
  late Directory dir;
  late Box<dynamic> settingsBox;
  late Box<dynamic> serverBox;
  late FakeWalletServer server;

  setUp(() async {
    dir = await initTestHive();
    settingsBox = await openMemoryBox();
    serverBox = await openMemoryBox();
    server = FakeWalletServer(serverBox);
  });
  tearDown(() => disposeTestHive(dir));

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> serverHas(Wallet wallet) => serverBox.put(
    LocalWalletRepository.walletKey,
    jsonEncode(wallet.toJson()),
  );

  Wallet onServer() => Wallet.fromJson(
    (jsonDecode(
      serverBox.get(LocalWalletRepository.walletKey) as String,
    ) as Map).cast<String, Object?>(),
  );

  ProviderContainer container({List<Override> extra = const []}) {
    final c = ProviderContainer(
      overrides: [
        settingsBoxProvider.overrideWithValue(settingsBox),
        walletRepositoryProvider.overrideWithValue(server),
        ...extra,
      ],
    );
    addTearDown(c.dispose);
    c.listen(walletControllerProvider, (_, _) {});
    return c;
  }

  WalletController wallet(ProviderContainer c) =>
      c.read(walletControllerProvider.notifier);

  Wallet shown(ProviderContainer c) => c.read(walletControllerProvider).wallet;

  test('refresh loads the server wallet', () async {
    await serverHas(const Wallet(coins: 120, items: {PowerUp.skip: 2}));
    final c = container();
    await wallet(c).refresh();
    expect(shown(c), const Wallet(coins: 120, items: {PowerUp.skip: 2}));
  });

  test('using a power-up takes it at once; the server hears after the '
      'game ends, once', () async {
    await serverHas(const Wallet(items: {PowerUp.freeze: 3}));
    final c = container();
    await wallet(c).refresh();

    expect(await wallet(c).use('gameAAAAAA', PowerUp.freeze), isTrue);
    expect(await wallet(c).use('gameAAAAAA', PowerUp.freeze), isTrue);
    expect(shown(c).count(PowerUp.freeze), 1);
    await wallet(c).sync();
    expect(server.spends, isEmpty, reason: 'game still running');

    wallet(c).endGame('gameAAAAAA');
    await settle();
    expect(server.spends, hasLength(1));
    expect(server.spends.single.$2, {PowerUp.freeze: 2});
    expect(onServer().count(PowerUp.freeze), 1);
    expect(shown(c).count(PowerUp.freeze), 1, reason: 'not taken twice');

    await wallet(c).sync();
    expect(server.spends, hasLength(1), reason: 'nothing left to send');
  });

  test('none left: nothing is taken', () async {
    final c = container();
    expect(await wallet(c).use('gameAAAAAA', PowerUp.skip), isFalse);
    expect(shown(c), const Wallet());
  });

  test('offline: power-ups still work and are sent later, even after a '
      'restart', () async {
    await serverHas(const Wallet(items: {PowerUp.skip: 2}));
    final first = container();
    await wallet(first).refresh();
    server.online = false;
    await wallet(first).use('gameAAAAAA', PowerUp.skip);
    wallet(first).endGame('gameAAAAAA');
    await settle();
    expect(shown(first).count(PowerUp.skip), 1);
    expect(onServer().count(PowerUp.skip), 2);
    first.dispose();

    final second = container();
    expect(shown(second).count(PowerUp.skip), 1, reason: 'kept on device');
    server.online = true;
    await wallet(second).refresh();
    expect(onServer().count(PowerUp.skip), 1);
    expect(shown(second).count(PowerUp.skip), 1);
  });

  test('use the server refuses (spent elsewhere): the server wins', () async {
    await serverHas(const Wallet(items: {PowerUp.revive: 1}));
    final c = container();
    await wallet(c).refresh();
    // Spent on another device meanwhile.
    await serverHas(const Wallet());
    await wallet(c).use('gameAAAAAA', PowerUp.revive);
    wallet(c).endGame('gameAAAAAA');
    await settle();
    expect(shown(c), const Wallet());
  });

  test('buying with coins', () async {
    await serverHas(const Wallet(coins: 50));
    final c = container();
    await wallet(c).refresh();
    expect(await wallet(c).buy(PowerUp.fiftyFifty), isTrue);
    expect(shown(c), const Wallet(coins: 30, items: {PowerUp.fiftyFifty: 1}));
    expect(await wallet(c).buy(PowerUp.revive), isFalse);
    expect(c.read(walletControllerProvider).message, 'Not enough coins.');
    server.online = false;
    expect(await wallet(c).buy(PowerUp.fiftyFifty), isFalse);
    expect(c.read(walletControllerProvider).message, contains("Couldn't"));
    expect(shown(c).coins, 30);
  });

  group('coin packs', () {
    late FakeStoreGateway store;
    late FakePurchaseVerifier verifier;

    ProviderContainer shop() {
      store = FakeStoreGateway();
      verifier = FakePurchaseVerifier();
      final c = container(
        extra: [
          monetizationEnabledProvider.overrideWithValue(true),
          storeGatewayProvider.overrideWithValue(store),
          purchaseVerifierProvider.overrideWithValue(verifier),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(
              user: const AppUser(uid: 'player1', method: SignInMethod.guest),
            ),
          ),
        ],
      );
      c.listen(purchaseControllerProvider, (_, _) {});
      return c;
    }

    StorePurchase pack(CoinPack pack) => FakeStoreGateway.purchase(
      StorePurchaseStatus.purchased,
      productId: pack.productId,
    );

    test('loads prices; coins added only after the server confirms, then '
        'consumed', () async {
      final c = shop();
      await c.read(purchaseControllerProvider.notifier).start();
      await settle();
      expect(
        c.read(purchaseControllerProvider).coinPrices.keys,
        CoinPack.values,
      );

      await c
          .read(purchaseControllerProvider.notifier)
          .buyCoins(CoinPack.medium);
      expect(store.consumableBuys, [CoinPack.medium.productId]);

      store.emit([pack(CoinPack.medium)]);
      await settle();
      expect(verifier.verified.single.productId, CoinPack.medium.productId);
      expect(shown(c).coins, CoinPack.medium.coins);
      expect(store.consumed, hasLength(1));
      expect(
        c.read(purchaseControllerProvider).message,
        '${CoinPack.medium.coins} coins added. Thank you!',
      );
    });

    test('not confirmed: no coins and not consumed (retried later)', () async {
      final c = shop();
      verifier.outcome = VerifyOutcome.retry;
      await c.read(purchaseControllerProvider.notifier).start();
      store.emit([pack(CoinPack.small)]);
      await settle();
      expect(shown(c).coins, 0);
      expect(store.consumed, isEmpty);
    });

    test('refused by the store: no coins', () async {
      final c = shop();
      verifier.outcome = VerifyOutcome.invalid;
      await c.read(purchaseControllerProvider.notifier).start();
      store.emit([pack(CoinPack.large)]);
      await settle();
      expect(shown(c).coins, 0);
      expect(store.consumed, isEmpty);
      expect(
        c.read(purchaseControllerProvider).message,
        "This purchase couldn't be verified.",
      );
    });
  });
}
