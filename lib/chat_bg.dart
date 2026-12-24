import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Slow animated background used behind every chat.
/// Glowing blue orbs drift around and small particles float upward.
class ChatBackground extends StatefulWidget {
  const ChatBackground({super.key});

  @override
  State<ChatBackground> createState() => _ChatBackgroundState();
}

class _ChatBackgroundState extends State<ChatBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 24))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _BgPainter(_c.value),
          ),
        ),
      ),
    );
  }
}

class _Orb {
  final double x, y, r, phase;
  final int k;
  final Color color;
  const _Orb(this.x, this.y, this.r, this.phase, this.k, this.color);
}

class _Dot {
  final double x, seed, size;
  final int k;
  const _Dot(this.x, this.seed, this.size, this.k);
}

class _BgPainter extends CustomPainter {
  final double t;
  _BgPainter(this.t);

  static const _orbs = <_Orb>[
    _Orb(0.2, 0.2, 0.55, 0.0, 1, Color(0xFF1E90FF)),
    _Orb(0.85, 0.35, 0.5, 0.3, 1, Color(0xFF0050E6)),
    _Orb(0.3, 0.75, 0.6, 0.6, 1, Color(0xFF00A2FF)),
    _Orb(0.8, 0.9, 0.45, 0.85, 2, Color(0xFF3A3FE0)),
  ];

  static final List<_Dot> _dots = () {
    final r = math.Random(11);
    return List.generate(
      22,
      (_) => _Dot(
        r.nextDouble(),
        r.nextDouble(),
        1.2 + r.nextDouble() * 2.2,
        1 + r.nextInt(3),
      ),
    );
  }();

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF050A14), Color(0xFF06142B), Color(0xFF050A14)],
        ).createShader(rect),
    );

    final base = s.shortestSide;
    for (final o in _orbs) {
      final a = 2 * math.pi * (t * o.k + o.phase);
      final cx = (o.x + 0.10 * math.sin(a)) * s.width;
      final cy = (o.y + 0.08 * math.cos(a)) * s.height;
      final radius = o.r * base;
      canvas.drawCircle(
        Offset(cx, cy),
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              o.color.withOpacity(0.22),
              o.color.withOpacity(0.0),
            ],
          ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius)),
      );
    }

    for (final d in _dots) {
      final life = (t * d.k + d.seed) % 1.0;
      final y = s.height * (1.05 - life * 1.1);
      final x = (d.x + 0.02 * math.sin(2 * math.pi * (life * 2 + d.seed))) *
          s.width;
      final alpha = math.sin(math.pi * life).clamp(0.0, 1.0) * 0.45;
      canvas.drawCircle(
        Offset(x, y),
        d.size,
        Paint()..color = const Color(0xFF7CC4FF).withOpacity(alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BgPainter old) => old.t != t;
}
