import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';

/// Countdown bar. Turns amber, then red, as time runs out.
class TimerBar extends StatelessWidget {
  const TimerBar({
    required this.fraction,
    required this.remaining,
    this.pulse = false,
    super.key,
  });

  /// 1 → 0.
  final double fraction;
  final Duration remaining;

  /// Whether the clock is running; the seconds pulse in the danger zone.
  final bool pulse;

  static const double warningFraction = 0.5;
  static const double dangerFraction = 0.25;

  static Color colorFor(double fraction) {
    if (fraction <= dangerFraction) return AppColors.error;
    if (fraction <= warningFraction) return AppColors.highlight;
    return AppColors.accent;
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(fraction);
    // Round up so "0" only shows once time has actually run out.
    final seconds = (remaining.inMilliseconds / 1000).ceil();
    // Beat once per second in the danger zone: big on the second, easing
    // back. Derived from the clock itself, so no extra animation controller.
    var scale = 1.0;
    if (pulse &&
        fraction <= dangerFraction &&
        !MediaQuery.disableAnimationsOf(context)) {
      final intoSecond = 1 - (remaining.inMilliseconds % 1000) / 1000;
      final beat = 1 - intoSecond;
      scale = 1 + 0.35 * beat * beat * beat;
    }
    return Semantics(
      label: '$seconds seconds left',
      excludeSemantics: true,
      child: Row(
        children: [
          Icon(Icons.timer_rounded, color: color, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 12,
                color: AppColors.surface,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  key: const Key('game_timer_fill'),
                  widthFactor: fraction.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.6),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: 28,
            child: Transform.scale(
              key: const Key('game_timer_pulse'),
              scale: scale,
              alignment: Alignment.centerRight,
              child: Text(
                '$seconds',
                key: const Key('game_timer_seconds'),
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
