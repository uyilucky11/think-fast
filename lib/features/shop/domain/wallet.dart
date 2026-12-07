import 'power_up.dart';

/// A player's coins and power-ups.
class Wallet {
  const Wallet({this.coins = 0, this.items = const {}});

  /// What every new player starts with (granted by the server once).
  static const Wallet starter = Wallet(
    items: {
      PowerUp.fiftyFifty: 1,
      PowerUp.freeze: 1,
      PowerUp.skip: 1,
      PowerUp.revive: 1,
    },
  );

  factory Wallet.fromJson(Map<String, Object?> json) {
    final coins = json['coins'];
    final rawItems = json['items'];
    return Wallet(
      coins: coins is int && coins > 0 ? coins : 0,
      items: {
        if (rawItems is Map)
          for (final MapEntry(:key, :value) in rawItems.entries)
            if (PowerUp.tryParse(key as String?) case final p?)
              if (value is int && value > 0) p: value,
      },
    );
  }

  final int coins;
  final Map<PowerUp, int> items;

  int count(PowerUp powerUp) => items[powerUp] ?? 0;

  /// This wallet with [uses] taken away (never below zero).
  Wallet minus(Map<PowerUp, int> uses) => Wallet(
    coins: coins,
    items: {
      for (final p in PowerUp.values)
        if (count(p) - (uses[p] ?? 0) > 0) p: count(p) - (uses[p] ?? 0),
    },
  );

  /// Buys [quantity] of [powerUp] with coins, or null if it can't afford it.
  Wallet? buy(PowerUp powerUp, int quantity) {
    final cost = powerUp.price * quantity;
    if (quantity <= 0 || cost > coins) return null;
    return Wallet(
      coins: coins - cost,
      items: {...items, powerUp: count(powerUp) + quantity},
    );
  }

  Wallet addCoins(int amount) => Wallet(coins: coins + amount, items: items);

  Map<String, Object?> toJson() => {
    'coins': coins,
    'items': {
      for (final MapEntry(:key, :value) in items.entries) key.id: value,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is Wallet &&
      other.coins == coins &&
      PowerUp.values.every((p) => other.count(p) == count(p));

  @override
  int get hashCode =>
      Object.hash(coins, Object.hashAll(PowerUp.values.map(count)));

  @override
  String toString() =>
      'Wallet($coins coins, ${[for (final p in PowerUp.values) '${p.id}: ${count(p)}'].join(', ')})';
}
