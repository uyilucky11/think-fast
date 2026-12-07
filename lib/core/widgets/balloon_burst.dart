import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// A one-shot burst of balloons that float up from the bottom of its area,
/// swaying as they rise; a few pop on the way, in time with the pops in the
/// "celebrate" sound. Never intercepts touches, and renders nothing when the
/// platform asks for reduced motion.
class BalloonBurst extends StatefulWidget {
  const BalloonBurst({this.balloonCount = 16, this.seed = 11, super.key});

  final int balloonCount;

  /// Fixed seed so the burst looks the same every time (and in tests).
  final int seed;

  static const Duration duration = Duration(milliseconds: 4200);

  /// When balloons pop, in seconds; matches the pops in
  /// `GameSound.celebrate` (see tool/generate_sounds.dart).
  static const List<double> popTimes = [0.62, 0.80, 0.93, 1.12];

  @override
  State<BalloonBurst> createState() => _BalloonBurstState();
}

class _Balloon {
  _Balloon(Random random, this.popAt)
    : x = 0.06 + random.nextDouble() * 0.88,
      // Balloons that pop start at once and rise fast, so they are well up
      // the screen when their pop sounds.
      delay = popAt != null ? 0 : random.nextDouble() * 0.9,
      speed = popAt != null
          ? 0.6 + random.nextDouble() * 0.25
          : 0.32 + random.nextDouble() * 0.22,
      radius = 22 + random.nextDouble() * 14,
      swayPhase = random.nextDouble() * 2 * pi,
      swayRate = 1.4 + random.nextDouble() * 1.2,
      color = _colors[random.nextInt(_colors.length)];

  static const _colors = [
    AppColors.accent,
    AppColors.highlight,
    AppColors.primary,
    AppColors.success,
    AppColors.error,
    Color(0xFFFF6EC7), // pink
  ];

  /// Horizontal start, as a fraction of the area's width.
  final double x;

  /// Seconds before this balloon starts rising.
  final double delay;

  /// Rise speed in area heights per second.
  final double speed;
  final double radius;
  final double swayPhase;
  final double swayRate;
  final Color color;

  /// Seconds at which it pops, or null if it floats away.
  final double? popAt;

  /// Centre of the balloon at [seconds], in an area of [size].
  Offset position(double seconds, Size size) {
    final t = max(0.0, seconds - delay);
    // Start just below the bottom edge; ease in so they lift off gently.
    final rise = speed * size.height * (t + 0.6 * t * t / (1 + t));
    final sway = sin(swayPhase + t * swayRate) * radius * 0.7;
    return Offset(x * size.width + sway, size.height + radius * 2.2 - rise);
  }
}

class _BalloonBurstState extends State<BalloonBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: BalloonBurst.duration,
  );
  late final List<_Balloon> _balloons;

  @override
  void initState() {
    super.initState();
    final random = Random(widget.seed);
    _balloons = [
      for (var i = 0; i < widget.balloonCount; i++)
        _Balloon(
          random,
          i < BalloonBurst.popTimes.length ? BalloonBurst.popTimes[i] : null,
        ),
    ];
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
          key: const Key('balloon_burst'),
          painter: _BalloonPainter(_balloons, _controller),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _BalloonPainter extends CustomPainter {
  _BalloonPainter(this.balloons, this.progress) : super(repaint: progress);

  final List<_Balloon> balloons;
  final Animation<double> progress;

  static const _popDuration = 0.28;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t == 0 || t == 1) return;
    final seconds = t * BalloonBurst.duration.inMilliseconds / 1000;
    final fade = t < 0.85 ? 1.0 : (1 - t) / 0.15;

    for (final b in balloons) {
      final popAt = b.popAt;
      if (popAt != null && seconds >= popAt) {
        final since = seconds - popAt;
        if (since < _popDuration) {
          _drawPop(canvas, b.position(popAt, size), b, since / _popDuration);
        }
        continue;
      }
      _drawBalloon(canvas, b.position(seconds, size), b, seconds, fade);
    }
  }

  void _drawBalloon(
    Canvas canvas,
    Offset c,
    _Balloon b,
    double seconds,
    double fade,
  ) {
    final r = b.radius;
    final body = Rect.fromCenter(center: c, width: r * 2, height: r * 2.4);
    if (body.bottom < -r * 3) return; // floated away

    // String, trailing behind the sway.
    final knot = Offset(c.dx, body.bottom);
    final lag = cos(b.swayPhase + seconds * b.swayRate) * r * 0.5;
    final string = Path()
      ..moveTo(knot.dx, knot.dy + r * 0.18)
      ..quadraticBezierTo(
        knot.dx - lag,
        knot.dy + r * 1.1,
        knot.dx + lag * 0.4,
        knot.dy + r * 2.2,
      );
    canvas.drawPath(
      string,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Knot.
    canvas.drawPath(
      Path()
        ..moveTo(knot.dx, knot.dy - 1)
        ..lineTo(knot.dx - r * 0.14, knot.dy + r * 0.2)
        ..lineTo(knot.dx + r * 0.14, knot.dy + r * 0.2)
        ..close(),
      Paint()..color = b.color.withValues(alpha: fade),
    );

    // Body, lit from the top left.
    canvas.drawOval(
      body,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.9,
          colors: [
            Color.lerp(b.color, Colors.white, 0.35)!.withValues(alpha: fade),
            b.color.withValues(alpha: fade),
            Color.lerp(b.color, Colors.black, 0.25)!.withValues(alpha: fade),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(body),
    );

    // Shine.
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(-r * 0.38, -r * 0.5),
        width: r * 0.36,
        height: r * 0.6,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.45 * fade),
    );
  }

  /// A quick ring of shreds flying outwards as the balloon pops.
  void _drawPop(Canvas canvas, Offset c, _Balloon b, double p) {
    final paint = Paint()
      ..color = b.color.withValues(alpha: 1 - p)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final reach = b.radius * (0.6 + 1.4 * Curves.easeOut.transform(p));
    for (var i = 0; i < 10; i++) {
      final a = i * pi / 5 + b.swayPhase;
      final dir = Offset(cos(a), sin(a));
      canvas.drawLine(c + dir * reach * 0.7, c + dir * reach, paint);
    }
  }

  @override
  bool shouldRepaint(_BalloonPainter oldDelegate) =>
      oldDelegate.balloons != balloons;
}
