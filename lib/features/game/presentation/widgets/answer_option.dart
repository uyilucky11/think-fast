import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';

enum AnswerOptionState {
  /// Selectable.
  idle,

  /// Revealed as the right answer.
  correct,

  /// The player's wrong pick.
  wrong,

  /// Another option once the question is resolved.
  dimmed,
}

/// One answer button on the game screen.
class AnswerOption extends StatelessWidget {
  const AnswerOption({
    required this.index,
    required this.text,
    required this.state,
    required this.onTap,
    super.key,
  });

  final int index;
  final String text;
  final AnswerOptionState state;

  /// Null once the question is resolved.
  final VoidCallback? onTap;

  static const double height = 54;
  static const double _iconSize = 24;

  @override
  Widget build(BuildContext context) {
    final (background, border, foreground, icon) = switch (state) {
      AnswerOptionState.idle => (
        AppColors.surface,
        AppColors.outline,
        AppColors.textPrimary,
        null,
      ),
      AnswerOptionState.correct => (
        AppColors.success.withValues(alpha: 0.2),
        AppColors.success,
        AppColors.textPrimary,
        Icons.check_circle_rounded,
      ),
      AnswerOptionState.wrong => (
        AppColors.error.withValues(alpha: 0.2),
        AppColors.error,
        AppColors.textPrimary,
        Icons.cancel_rounded,
      ),
      AnswerOptionState.dimmed => (
        AppColors.surface.withValues(alpha: 0.5),
        AppColors.outline.withValues(alpha: 0.5),
        AppColors.textDisabled,
        null,
      ),
    };
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: onTap != null,
      label:
          'Option ${index + 1}: $text'
          '${state == AnswerOptionState.correct ? ', correct answer' : ''}'
          '${state == AnswerOptionState.wrong ? ', wrong' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('answer_option_$index'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            constraints: const BoxConstraints(minHeight: height),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              border: Border.all(color: border, width: 2),
            ),
            // No A/B/C badges: some answers are themselves letters (logic
            // puzzles about "A", "B" and "C"), which made badges confusing.
            child: Row(
              children: [
                const SizedBox(width: _iconSize),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: textTheme.titleMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: _iconSize,
                  child: icon == null
                      ? null
                      : Icon(icon, color: border, size: _iconSize),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
