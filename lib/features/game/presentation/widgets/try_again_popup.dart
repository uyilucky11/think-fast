import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../../core/widgets/game_button.dart';

/// The brain mascot popping up at the end of a game with a speech bubble
/// asking "Wanna try again?". Covers the results screen with a dim
/// backdrop; tapping the backdrop or "Not now" closes it.
class TryAgainPopup extends StatefulWidget {
  const TryAgainPopup({
    required this.onPlayAgain,
    required this.onDismiss,
    super.key,
  });

  static const String message = 'Wanna try again?';

  final VoidCallback onPlayAgain;
  final VoidCallback onDismiss;

  @override
  State<TryAgainPopup> createState() => _TryAgainPopupState();
}

class _TryAgainPopupState extends State<TryAgainPopup>
    with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  /// Gentle up-and-down float of the avatar once it has popped in.
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pop.value = 1;
    } else {
      _pop.forward().whenComplete(() {
        // A few bobs, then rest (an endless loop keeps the screen busy).
        if (mounted) _float.repeat(reverse: true, count: 6);
      });
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fade = CurvedAnimation(parent: _pop, curve: Curves.easeOut);
    final scale = CurvedAnimation(parent: _pop, curve: Curves.elasticOut);

    return Positioned.fill(
      key: const Key('try_again_popup'),
      child: FadeTransition(
        opacity: fade,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('try_again_backdrop'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onDismiss,
                child: ColoredBox(
                  color: AppColors.backgroundDeep.withValues(alpha: 0.75),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: ScaleTransition(
                      scale: scale,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: _SpeechBubble(
                              child: Text(
                                TryAgainPopup.message,
                                key: const Key('try_again_message'),
                                textAlign: TextAlign.center,
                                style: textTheme.headlineSmall?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          AnimatedBuilder(
                            animation: _float,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(
                                0,
                                math.sin(_float.value * math.pi) * -6,
                              ),
                              child: child,
                            ),
                            child: const Center(child: _Avatar()),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          GameButton(
                            key: const Key('try_again_yes'),
                            label: "LET'S GO!",
                            icon: Icons.replay_rounded,
                            onPressed: widget.onPlayAgain,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          GameButton(
                            key: const Key('try_again_no'),
                            label: 'Not now',
                            variant: GameButtonVariant.secondary,
                            onPressed: widget.onDismiss,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The brain-and-bolt mascot in a glowing round frame, with a wink.
class _Avatar extends StatelessWidget {
  const _Avatar();

  static const double size = 120;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size + 16,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              margin: const EdgeInsets.all(8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.surface,
                border: Border.all(color: AppColors.accent, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.accent.withValues(alpha: 0.45),
                    blurRadius: 24,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: const AppLogo(size: size - 28, showWordmark: false),
            ),
            const Positioned(
              right: 0,
              bottom: 0,
              child: Text('😉', style: TextStyle(fontSize: 34)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded bubble with a tail pointing down at the avatar.
class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _BubblePainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.md + _BubblePainter.tail,
        ),
        child: child,
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter();

  static const double tail = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - tail),
      const Radius.circular(AppSpacing.radiusLg),
    );
    final cx = size.width / 2;
    final pointer = Path()
      // Starts a little inside the body so the union has no seam.
      ..moveTo(cx - tail, size.height - tail - 2)
      ..lineTo(cx, size.height)
      ..lineTo(cx + tail, size.height - tail - 2)
      ..close();
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(body),
      pointer,
    );
    canvas
      ..drawPath(path, Paint()..color = AppColors.surface)
      ..drawPath(
        path,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) => false;
}
