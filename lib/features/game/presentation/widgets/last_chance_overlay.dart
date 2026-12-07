import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/game_button.dart';
import '../../../shop/domain/power_up.dart';
import 'power_up_bar.dart';

/// Shown when the game would end: keep going with an Extra life, or not.
/// Turns itself down after [timeout] unless the player is buying one.
class LastChanceOverlay extends StatefulWidget {
  const LastChanceOverlay({
    required this.outOfTime,
    required this.owned,
    required this.coins,
    required this.busy,
    required this.onRevive,
    required this.onBuyAndRevive,
    required this.onDecline,
    super.key,
  });

  static const Duration timeout = Duration(seconds: 8);

  /// Time ran out (Time Attack) rather than lives.
  final bool outOfTime;

  /// Extra lives the player has.
  final int owned;
  final int coins;

  /// A purchase is going on.
  final bool busy;
  final VoidCallback onRevive;
  final VoidCallback onBuyAndRevive;
  final VoidCallback onDecline;

  @override
  State<LastChanceOverlay> createState() => _LastChanceOverlayState();
}

class _LastChanceOverlayState extends State<LastChanceOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdown =
      AnimationController(vsync: this, duration: LastChanceOverlay.timeout)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDecline();
        })
        ..forward();

  @override
  void didUpdateWidget(LastChanceOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Never time out in the middle of a purchase.
    if (widget.busy) {
      _countdown.stop();
    } else if (oldWidget.busy) {
      _countdown.forward();
    }
  }

  @override
  void dispose() {
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    const price = PowerUp.revive;
    final canBuy = widget.coins >= price.price;
    return Positioned.fill(
      child: ColoredBox(
        key: const Key('game_last_chance'),
        color: AppColors.backgroundDeep.withValues(alpha: 0.94),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      powerUpIcon(PowerUp.revive),
                      size: 64,
                      color: AppColors.error,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      widget.outOfTime ? "TIME'S UP!" : 'OUT OF LIVES!',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      widget.outOfTime
                          ? 'Keep going with ${GamePowerUps.reviveTime.inSeconds} '
                                'more seconds?'
                          : 'Keep going with one more life?',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyLarge?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AnimatedBuilder(
                      animation: _countdown,
                      builder: (context, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: 1 - _countdown.value,
                          minHeight: 6,
                          color: AppColors.highlight,
                          backgroundColor: AppColors.surfaceHigh,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.owned > 0)
                      GameButton(
                        key: const Key('last_chance_use'),
                        label: 'Use Extra life (${widget.owned} left)',
                        icon: Icons.favorite_rounded,
                        onPressed: widget.busy ? null : widget.onRevive,
                      )
                    else
                      GameButton(
                        key: const Key('last_chance_buy'),
                        label: 'Extra life · ${price.price} coins',
                        icon: Icons.monetization_on_rounded,
                        onPressed: widget.busy || !canBuy
                            ? null
                            : widget.onBuyAndRevive,
                      ),
                    const SizedBox(height: AppSpacing.md),
                    GameButton(
                      key: const Key('last_chance_decline'),
                      label: 'No thanks',
                      variant: GameButtonVariant.secondary,
                      onPressed: widget.busy ? null : widget.onDecline,
                    ),
                    if (widget.owned == 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'You have ${widget.coins} coins.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
