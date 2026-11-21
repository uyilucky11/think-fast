import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// A one-shot confetti burst drawn over its area. Plays once when built and
/// never intercepts touches. Renders nothing when the platform asks for
/// reduced motion.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({this.particleCount = 80, this.seed = 7, super.key});

  final int particleCount;

  /// Fixed seed so the burst looks the same every time (and in tests).
  final int seed;

  static const Duration duration = Duration(milliseconds: 2200);

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _Particle {
  _Particle(Random random)
    : angle = -pi / 2 + (random.nextDouble() - 0.5) * pi * 0.9,
      speed = 0.55 + random.nextDouble() * 0.6,
      spin = (random.nextDouble() - 0.5) * 12,
      size = 6 + random.nextDouble() * 6,
      color = _colors[random.nextInt(_colors.length)];

  static const _colors = [
    AppColors.accent,
    AppColors.highlight,
    AppColors.primary,
    AppColors.success,
    AppColors.error,
  ];

  /// Launch direction (radians, upward-biased).
  final double angle;

  /// Launch speed as a fraction of the area's height per second.
  final double speed;
  final double spin;
  final double size;
  final Color color;
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ConfettiBurst.duration,
  );
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final random = Random(widget.seed);
    _particles = List.generate(widget.particleCount, (_) => _Particle(random));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const Key('confetti_burst'),
          painter: _ConfettiPainter(_particles, _controller),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.particles, this.progress) : super(repaint: progress);

  final List<_Particle> particles;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t == 0 || t == 1) return;
    final seconds = t * ConfettiBurst.duration.inMilliseconds / 1000;
    final origin = Offset(size.width / 2, size.height * 0.35);
    const gravity = 0.9; // area heights per second²
    final fade = t < 0.75 ? 1.0 : (1 - t) / 0.25;
    final paint = Paint();

    for (final p in particles) {
      final vx = cos(p.angle) * p.speed * size.height;
      final vy = sin(p.angle) * p.speed * size.height;
      final position =
          origin +
          Offset(
            vx * seconds,
            vy * seconds + 0.5 * gravity * size.height * seconds * seconds,
          );
      paint.color = p.color.withValues(alpha: fade);
      canvas
        ..save()
        ..translate(position.dx, position.dy)
        ..rotate(p.spin * seconds)
        ..drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.size,
            height: p.size * 0.5,
          ),
          paint,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.particles != particles;
}
