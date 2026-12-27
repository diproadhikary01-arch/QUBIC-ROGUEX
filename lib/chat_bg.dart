import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Chat background: dark hex grid, a slow light sweep and pulsing nodes.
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
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 9))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The background always keeps the full screen size, so it does not move or
    // repaint when the keyboard opens and the chat area gets smaller
    final screen = MediaQuery.sizeOf(context);

    return IgnorePointer(
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minWidth: screen.width,
          maxWidth: screen.width,
          minHeight: screen.height,
          maxHeight: screen.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // painted once, not repainted every frame
              const RepaintBoundary(
                child: CustomPaint(painter: _GridPainter()),
              ),
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) => CustomPaint(
                    painter: _SweepPainter(_c.value),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF050A14), Color(0xFF040812)],
        ).createShader(rect),
    );

    const r = 26.0;
    final h = math.sqrt(3) * r;
    final path = Path();
    int col = 0;
    for (double x = 0; x < s.width + r * 2; x += r * 1.5, col++) {
      final off = col.isOdd ? h / 2 : 0.0;
      for (double y = -h; y < s.height + h; y += h) {
        final cx = x;
        final cy = y + off;
        for (int i = 0; i < 6; i++) {
          final a = math.pi / 3 * i;
          final px = cx + r * math.cos(a);
          final py = cy + r * math.sin(a);
          if (i == 0) {
            path.moveTo(px, py);
          } else {
            path.lineTo(px, py);
          }
        }
        path.close();
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF1E90FF).withOpacity(0.07),
    );
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) => false;
}

class _SweepPainter extends CustomPainter {
  final double t;
  _SweepPainter(this.t);

  static const _nodes = <Offset>[
    Offset(0.15, 0.18),
    Offset(0.78, 0.12),
    Offset(0.9, 0.46),
    Offset(0.22, 0.58),
    Offset(0.6, 0.78),
    Offset(0.12, 0.9),
  ];

  @override
  void paint(Canvas canvas, Size s) {
    // diagonal light band moving across the screen
    final travel = s.width + s.height + 400;
    final pos = -200 + t * travel;
    canvas.save();
    canvas.translate(pos, 0);
    canvas.rotate(0.45);
    const bandW = 150.0;
    final band = Rect.fromLTWH(-bandW / 2, -s.height, bandW, s.height * 3);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFF1E90FF).withOpacity(0.0),
            const Color(0xFF1E90FF).withOpacity(0.09),
            const Color(0xFF1E90FF).withOpacity(0.0),
          ],
        ).createShader(band),
    );
    canvas.restore();

    // pulsing nodes
    for (int i = 0; i < _nodes.length; i++) {
      final n = _nodes[i];
      final pulse =
          0.5 + 0.5 * math.sin(2 * math.pi * (t * 2 + i / _nodes.length));
      final c = Offset(n.dx * s.width, n.dy * s.height);
      canvas.drawCircle(
        c,
        3 + pulse * 2,
        Paint()..color = const Color(0xFF7CC4FF).withOpacity(0.10 + 0.22 * pulse),
      );
      canvas.drawCircle(
        c,
        8 + pulse * 10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF1E90FF).withOpacity(0.18 * (1 - pulse)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SweepPainter old) => old.t != t;
}
