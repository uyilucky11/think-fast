import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/game_rules.dart';

/// Top bar: pause button, remaining lives and score.
class GameHud extends StatelessWidget {
  const GameHud({
    required this.lives,
    required this.maxLives,
    required this.score,
    required this.onPause,
    super.key,
  });

  final int lives;

  /// Null hides the hearts (modes without lives).
  final int? maxLives;
  final int score;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        IconButton(
          key: const Key('game_pause_button'),
          onPressed: onPause,
          tooltip: 'Pause',
          icon: const Icon(Icons.pause_rounded),
          style: IconButton.styleFrom(
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        if (maxLives case final maxLives?)
          Semantics(
            label: '$lives of $maxLives lives left',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < maxLives; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Icon(
                        i < lives
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        key: ValueKey(i < lives),
                        color: i < lives
                            ? AppColors.error
                            : AppColors.textDisabled,
                        size: 24,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const Spacer(),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'SCORE',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
                letterSpacing: 1.5,
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: Text(
                '$score',
                key: ValueKey(score),
                style: textTheme.headlineSmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Question number, category and the current combo.
class GameInfoRow extends StatelessWidget {
  const GameInfoRow({
    required this.questionNumber,
    required this.categoryLabel,
    this.totalQuestions,
    required this.streak,
    super.key,
  });

  final int questionNumber;

  /// Shown as "Q3/15" when the mode has a fixed length.
  final int? totalQuestions;
  final String categoryLabel;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final multiplier = GameRules.comboMultiplier(streak);
    return Row(
      children: [
        Text(
          totalQuestions == null
              ? 'Q$questionNumber'
              : 'Q$questionNumber/$totalQuestions',
          style: textTheme.titleMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // Expanded rather than Flexible + Spacer: a Spacer would claim half
        // of the free width and cut long labels like "General Knowledge".
        Expanded(
          child: Text(
            categoryLabel.toUpperCase(),
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(
              color: AppColors.accent,
              letterSpacing: 1.2,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, animation) =>
              ScaleTransition(scale: animation, child: child),
          child: streak >= 2
              ? _ComboChip(
                  key: ValueKey('combo_$streak'),
                  streak: streak,
                  multiplier: multiplier,
                )
              : const SizedBox.shrink(key: ValueKey('no_combo')),
        ),
      ],
    );
  }
}

class _ComboChip extends StatelessWidget {
  const _ComboChip({required this.streak, required this.multiplier, super.key});

  final int streak;
  final double multiplier;

  @override
  Widget build(BuildContext context) {
    final boosted = multiplier > 1;
    final label = boosted
        ? '$streak streak · x${_formatMultiplier(multiplier)}'
        : '$streak streak';
    return Container(
      key: const Key('game_combo_chip'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.highlight.withValues(alpha: boosted ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(
          color: AppColors.highlight.withValues(alpha: boosted ? 0.8 : 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.local_fire_department_rounded,
            color: AppColors.highlight,
            size: 16,
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppColors.highlight,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  static String _formatMultiplier(double value) =>
      value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}
