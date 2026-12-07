import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_info.dart';
import '../theme/app_colors.dart';

/// The THINK FAST mark: a glowing brain split by a lightning bolt (the same
/// artwork as the app icon, see tool/generate_icons.dart) above the
/// gradient wordmark.
class AppLogo extends StatelessWidget {
  const AppLogo({this.size = 120, this.showWordmark = true, super.key});

  /// Width and height of the brain mark. The wordmark scales with it.
  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final badge = SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _BrainBoltPainter()),
    );

    if (!showWordmark) return badge;

    return Semantics(
      label: AppInfo.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: badge),
          SizedBox(height: size * 0.2),
          ExcludeSemantics(
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) =>
                  AppColors.accentGradient.createShader(bounds),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  AppInfo.name,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.displayMedium
                      ?.copyWith(fontSize: size * 0.4, height: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Draws the brain-and-bolt mark in a square, in the coordinates of the icon
/// generator's "mark space" (0..1). Keep the two in step.
class _BrainBoltPainter extends CustomPainter {
  const _BrainBoltPainter();

  /// Lobes of the left hemisphere (x, y, radius); the right one mirrors it.
  static const _lobes = [
    (0.37, 0.24, 0.15),
    (0.22, 0.33, 0.15),
    (0.14, 0.50, 0.14),
    (0.22, 0.66, 0.14),
    (0.37, 0.73, 0.14),
    (0.36, 0.48, 0.18),
    // Fillers that soften the dips the icon smooths with a blended union.
    (0.27, 0.24, 0.12),
    (0.17, 0.41, 0.12),
    (0.17, 0.59, 0.12),
    (0.29, 0.73, 0.12),
  ];

  /// Folds: (x0, x1, y0, amplitude, phase) of y = y0 + amp*sin(x*21+phase).
  static const _folds = [
    (0.05, 0.36, 0.34, 0.040, 1.0),
    (0.18, 0.50, 0.51, 0.040, 3.4),
    (0.06, 0.35, 0.67, 0.036, 5.2),
  ];

  static const _bolt = [
    (0.60, 0.04),
    (0.24, 0.56),
    (0.47, 0.56),
    (0.36, 0.96),
    (0.78, 0.40),
    (0.54, 0.40),
    (0.68, 0.04),
  ];
  static const _boltSize = 0.78;
  static const _boltX = 0.5 - _boltSize / 2 + 0.01;
  static const _boltY = 0.5 - _boltSize / 2 + 0.02;
  static const _gap = 0.032;
  static const _fold = 0.020;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    Offset at(double x, double y) => Offset(x * s, y * s);

    final brain = Path();
    for (final (x, y, r) in _lobes) {
      brain
        ..addOval(Rect.fromCircle(center: at(x, y), radius: r * s))
        ..addOval(Rect.fromCircle(center: at(1 - x, y), radius: r * s));
    }

    final bolt = Path()
      ..addPolygon([
        for (final (x, y) in _bolt)
          at(_boltX + x * _boltSize, _boltY + y * _boltSize),
      ], true);

    // Cyan glow behind the brain.
    canvas.drawPath(
      brain,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.06),
    );

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawPath(
      brain,
      Paint()
        ..shader = const LinearGradient(
          colors: [AppColors.accent, AppColors.primary],
        ).createShader(Rect.fromPoints(at(0.085, 0.085), at(0.885, 0.885))),
    );
    // A soft highlight on the upper lobes.
    canvas.drawPath(
      brain,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.22),
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(
              Rect.fromCircle(center: at(0.32, 0.22), radius: 0.32 * s),
            ),
    );
    // Folds, kept inside the brain.
    canvas.save();
    canvas.clipPath(brain);
    final foldPaint = Paint()
      ..color = AppColors.backgroundDeep.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _fold * s
      ..strokeCap = StrokeCap.round;
    for (final (x0, x1, y0, amp, phase) in _folds) {
      for (final mirror in [false, true]) {
        final fold = Path();
        for (var i = 0; i <= 24; i++) {
          final x = x0 + (x1 - x0) * i / 24;
          final y = y0 + amp * math.sin(x * 21 + phase);
          final p = at(mirror ? 1 - x : x, y);
          i == 0 ? fold.moveTo(p.dx, p.dy) : fold.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(fold, foldPaint);
      }
    }
    canvas.restore();
    // Cut the channel along the midline and around the bolt.
    final clear = Paint()..blendMode = BlendMode.clear;
    canvas.drawRect(
      Rect.fromLTRB(
        at(0.5 - _gap * 1.35, 0).dx,
        0,
        at(0.5 + _gap * 1.35, 0).dx,
        s,
      ),
      clear,
    );
    canvas.drawPath(bolt, clear);
    canvas.drawPath(
      bolt,
      Paint()
        ..blendMode = BlendMode.clear
        ..style = PaintingStyle.stroke
        ..strokeWidth = _gap * 2 * s
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    // The bolt, white warming to gold at the tip.
    canvas.drawPath(
      bolt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFFFE69B)],
        ).createShader(Rect.fromLTWH(0, _boltY * s, s, _boltSize * s)),
    );
  }

  @override
  bool shouldRepaint(_BrainBoltPainter oldDelegate) => false;
}
