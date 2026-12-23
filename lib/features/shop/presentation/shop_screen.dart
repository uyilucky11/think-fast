import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/gradient_background.dart';
import '../../game/presentation/widgets/power_up_bar.dart';
import '../../monetization/application/purchase_controller.dart';
import '../application/wallet_controller.dart';
import '../domain/power_up.dart';

/// Coins and power-ups: buy power-ups with coins, and coins from the store.
class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});

  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  @override
  void initState() {
    super.initState();
    // Show the latest balance (and report any offline power-up use), once
    // this screen has been built: providers can't change mid-build.
    final wallet = ref.read(walletControllerProvider.notifier);
    unawaited(Future.microtask(wallet.refresh));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final walletState = ref.watch(walletControllerProvider);
    final wallet = walletState.wallet;
    final purchase = ref.watch(purchaseControllerProvider);

    // News from either controller, shown once as a snack bar.
    ref.listen(walletControllerProvider.select((s) => s.message), (_, m) {
      if (m != null) _snack(m);
    });
    ref.listen(purchaseControllerProvider.select((s) => s.message), (_, m) {
      if (m != null) _snack(m);
    });

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Shop'),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.home),
        ),
      ),
      body: GradientBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.maxContentWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  _BalanceCard(coins: wallet.coins),
                  const _SectionLabel('Power-ups'),
                  for (final p in PowerUp.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _PowerUpTile(
                        powerUp: p,
                        owned: wallet.count(p),
                        affordable: wallet.coins >= p.price,
                        busy: walletState.busy,
                        onBuy: () => unawaited(
                          ref.read(walletControllerProvider.notifier).buy(p),
                        ),
                      ),
                    ),
                  const _SectionLabel('Coins'),
                  if (!purchase.storeAvailable || purchase.coinPrices.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Text(
                          'Coin packs can be bought in the Android and '
                          'iPhone apps when the store is available.',
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final pack in CoinPack.values)
                      if (purchase.coinPrices[pack] case final price?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _CoinPackTile(
                            pack: pack,
                            price: price,
                            busy: purchase.busy,
                            onBuy: () => unawaited(
                              ref
                                  .read(purchaseControllerProvider.notifier)
                                  .buyCoins(pack),
                            ),
                          ),
                        ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Coins and power-ups are saved to your account, so they '
                    'come back after reinstalling when you sign in with the '
                    'same account. Power-ups used in leaderboard games are '
                    'checked by our server.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.coins});

  final int coins;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            const Icon(
              Icons.monetization_on_rounded,
              size: 40,
              color: AppColors.highlight,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your coins',
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '$coins',
                    key: const Key('shop_coins'),
                    style: textTheme.headlineMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerUpTile extends StatelessWidget {
  const _PowerUpTile({
    required this.powerUp,
    required this.owned,
    required this.affordable,
    required this.busy,
    required this.onBuy,
  });

  final PowerUp powerUp;
  final int owned;
  final bool affordable;
  final bool busy;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.surfaceHigh,
          child: Icon(powerUpIcon(powerUp), color: AppColors.accent),
        ),
        title: Text('${powerUp.label}  ·  you have $owned'),
        subtitle: Text(powerUp.description),
        trailing: FilledButton.icon(
          key: Key('shop_buy_${powerUp.id}'),
          onPressed: busy || !affordable ? null : onBuy,
          icon: const Icon(Icons.monetization_on_rounded, size: 18),
          label: Text('${powerUp.price}'),
        ),
      ),
    );
  }
}

class _CoinPackTile extends StatelessWidget {
  const _CoinPackTile({
    required this.pack,
    required this.price,
    required this.busy,
    required this.onBuy,
  });

  final CoinPack pack;
  final String price;
  final bool busy;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    // Extra coins per dollar over the small pack, at the store prices in the
    // README ($2, $4, $6, $8, $10). Update these if the prices change.
    final bonus = switch (pack) {
      CoinPack.small => null,
      CoinPack.medium => '+175% bonus',
      CoinPack.large => '+300% bonus',
      CoinPack.huge => '+525% bonus',
      CoinPack.mega => '+700% bonus',
    };
    return Card(
      child: ListTile(
        leading: const Icon(
          Icons.monetization_on_rounded,
          color: AppColors.highlight,
          size: 32,
        ),
        title: Text('${pack.coins} coins'),
        subtitle: bonus == null ? null : Text(bonus),
        trailing: FilledButton(
          key: Key('shop_pack_${pack.productId}'),
          onPressed: busy ? null : onBuy,
          child: Text(price),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.xs,
      AppSpacing.lg,
      0,
      AppSpacing.sm,
    ),
    child: Text(
      text.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: AppColors.textSecondary,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}
