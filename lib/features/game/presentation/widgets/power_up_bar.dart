import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../shop/domain/power_up.dart';

/// Icon for each power-up, shared by the game and the shop.
IconData powerUpIcon(PowerUp powerUp) => switch (powerUp) {
  PowerUp.fiftyFifty => Icons.filter_2_rounded,
  PowerUp.freeze => Icons.ac_unit_rounded,
  PowerUp.skip => Icons.skip_next_rounded,
  PowerUp.revive => Icons.favorite_rounded,
};

/// The 50/50, time freeze and skip buttons under the question.
class PowerUpBar extends StatelessWidget {
  const PowerUpBar({
    required this.counts,
    required this.enabled,
    required this.onUse,
    required this.onGetMore,
    super.key,
  });

  /// How many of each the player has.
  final Map<PowerUp, int> counts;

  /// Power-ups that can be used on this question right now.
  final Set<PowerUp> enabled;
  final ValueChanged<PowerUp> onUse;

  /// Tapped on a power-up the player has none of.
  final VoidCallback? onGetMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, p) in PowerUp.inQuestion.indexed) ...[
          if (i > 0) const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _PowerUpButton(
              powerUp: p,
              count: counts[p] ?? 0,
              enabled: enabled.contains(p),
              onTap: enabled.contains(p)
                  ? () => onUse(p)
                  : (counts[p] ?? 0) == 0
                  ? onGetMore
                  : null,
            ),
          ),
        ],
      ],
    );
  }
}

class _PowerUpButton extends StatelessWidget {
  const _PowerUpButton({
    required this.powerUp,
    required this.count,
    required this.enabled,
    required this.onTap,
  });

  final PowerUp powerUp;
  final int count;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = enabled ? AppColors.accent : AppColors.textDisabled;
    final empty = count == 0;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: empty
          ? '${powerUp.label}: none left, get more'
          : '${powerUp.label}: $count left',
      child: Material(
        color: AppColors.surface.withValues(alpha: enabled ? 0.95 : 0.6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          side: BorderSide(
            color: enabled
                ? AppColors.accent.withValues(alpha: 0.6)
                : AppColors.outline,
          ),
        ),
        child: InkWell(
          key: Key('powerup_${powerUp.id}'),
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(powerUpIcon(powerUp), size: 18, color: color),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      powerUp == PowerUp.freeze ? 'Freeze' : powerUp.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: enabled
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _CountBadge(count: count),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final empty = count == 0;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: empty ? AppColors.highlight : AppColors.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: empty
          ? const Icon(
              Icons.add_rounded,
              size: 14,
              color: AppColors.backgroundDeep,
            )
          : Text(
              count > 99 ? '99+' : '$count',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
  }
}
