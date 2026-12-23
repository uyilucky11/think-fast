/// Items a player can use during a game. Bought with coins in the shop.
///
/// The [id]s and [price]s are shared with the server
/// (functions/src/wallet.ts), which checks every purchase and every use.
enum PowerUp {
  /// Hides two wrong options on the current question.
  fiftyFifty('fifty', '50/50', 'Hides two wrong answers.', 20),

  /// Stops the clock for [GamePowerUps.freezeDuration].
  freeze('freeze', 'Time freeze', 'Stops the clock for 5 seconds.', 25),

  /// Moves on without points, without losing a life, keeping the combo.
  skip('skip', 'Skip', 'Next question. No life lost, combo kept.', 30),

  /// Once per game, after game over: one more life (or more time).
  revive(
    'revive',
    'Extra life',
    'Keep playing after game over, once per game.',
    60,
  );

  const PowerUp(this.id, this.label, this.description, this.price);

  /// Stable id used in saved data and by the server.
  final String id;
  final String label;
  final String description;

  /// Cost in coins.
  final int price;

  /// Power-ups that act on the current question (all but [revive]).
  static const List<PowerUp> inQuestion = [fiftyFifty, freeze, skip];

  static PowerUp? tryParse(String? id) {
    for (final p in values) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// How power-ups play out in a game. Shared with the server's replay.
abstract final class GamePowerUps {
  static const Duration freezeDuration = Duration(seconds: 5);

  /// Time a revive puts back on a shared clock (Time Attack).
  static const Duration reviveTime = Duration(seconds: 15);

  /// Revives allowed per game.
  static const int maxRevives = 1;
}

/// Coin packs sold through Google Play / the App Store. Create each as a
/// consumable product with this id in Play Console and App Store Connect.
enum CoinPack {
  small('coins_100', 100),
  medium('coins_550', 550),
  large('coins_1200', 1200),
  huge('coins_2500', 2500),
  mega('coins_4000', 4000);

  const CoinPack(this.productId, this.coins);

  final String productId;
  final int coins;

  static CoinPack? forProduct(String productId) {
    for (final pack in values) {
      if (pack.productId == productId) return pack;
    }
    return null;
  }
}
