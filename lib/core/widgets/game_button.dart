import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/game_feedback.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

enum GameButtonVariant { primary, secondary }

/// The main tappable button used throughout the game.
///
/// Shrinks slightly while pressed and plays the tap sound and haptic
/// (subject to the player's settings). Passing a null [onPressed] disables
/// it.
class GameButton extends ConsumerStatefulWidget {
  const GameButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.badge,
    this.variant = GameButtonVariant.primary,
    this.compact = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Optional small tag shown on the right, e.g. "SOON".
  final String? badge;
  final GameButtonVariant variant;

  /// Tighter padding, icon and text, for buttons placed side by side so the
  /// label still fits on small phones. (An explicit flag rather than a
  /// LayoutBuilder, which cannot sit inside the home screen's
  /// IntrinsicHeight.)
  final bool compact;

  @override
  ConsumerState<GameButton> createState() => _GameButtonState();
}

class _GameButtonState extends ConsumerState<GameButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  void _setPressed(bool value) {
    if (_enabled && _pressed != value) setState(() => _pressed = value);
  }

  void _handleTap() {
    if (!_enabled) return;
    ref.read(gameFeedbackProvider).emit(FeedbackEvent.tap);
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final isPrimary = widget.variant == GameButtonVariant.primary;
    final compact = widget.compact;
    final foreground = _enabled
        ? AppColors.textPrimary
        : AppColors.textDisabled;
    final textStyle = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: foreground, fontSize: isPrimary ? 20 : 16);

    final decoration = BoxDecoration(
      gradient: isPrimary && _enabled ? AppColors.primaryGradient : null,
      color: isPrimary && _enabled ? null : AppColors.surface,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      border: Border.all(
        color: isPrimary && _enabled ? Colors.transparent : AppColors.outline,
        width: 1.5,
      ),
      boxShadow: isPrimary && _enabled
          ? [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.5),
                blurRadius: _pressed ? 8 : 20,
                offset: Offset(0, _pressed ? 2 : 8),
              ),
            ]
          : null,
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      excludeSemantics: true,
      onTap: _enabled ? _handleTap : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: _handleTap,
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: isPrimary ? 64 : 56,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? AppSpacing.sm + 4 : AppSpacing.lg,
            ),
            decoration: decoration,
            child: Row(
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, color: foreground, size: compact ? 20 : 26),
                  SizedBox(width: compact ? AppSpacing.sm : AppSpacing.md),
                ],
                Expanded(
                  child: Text(
                    widget.label,
                    style: compact
                        ? textStyle?.copyWith(fontSize: 15)
                        : textStyle,
                    textAlign: widget.icon == null
                        ? TextAlign.center
                        : TextAlign.start,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.badge != null) _Badge(text: widget.badge!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.highlight.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.highlight,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
        ),
      ),
    );
  }
}
