import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Static chat background: deep navy, two soft blue glows and a faint hex grid.
class ChatBackground extends StatelessWidget {
  const ChatBackground({super.key});

  @override
  Widget build(BuildContext context) {
    // Keeps the full screen size, so it does not move when the keyboard opens
    final screen = MediaQuery.sizeOf(context);

    return IgnorePointer(
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minWidth: screen.width,
          maxWidth: screen.width,
          minHeight: screen.height,
          maxHeight: screen.height,
          child: const RepaintBoundary(
            child: CustomPaint(painter: _BackgroundPainter()),
          ),
        ),
      ),
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter();

  void _glow(Canvas canvas, Offset center, double radius, Color color) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withOpacity(0.0)],
        ).createShader(rect),
    );
  }

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;

    // Top colour is the same as the header
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF050A14), Color(0xFF050A14), Color(0xFF03060D)],
        ).createShader(rect),
    );

    // Glows stay away from the top, so no line shows under the header
    _glow(canvas, Offset(s.width, s.height * 0.45), s.width * 0.9,
        const Color(0xFF4C8DD9).withOpacity(0.14));
    _glow(canvas, Offset(0, s.height * 0.78), s.width * 0.95,
        const Color(0xFF2B579A).withOpacity(0.13));

    // Faint hex grid that fades out towards the bottom
    const r = 30.0;
    final h = math.sqrt(3) * r;
    final path = Path();
    int col = 0;
    for (double x = 0; x < s.width + r * 2; x += r * 1.5, col++) {
      final off = col.isOdd ? h / 2 : 0.0;
      for (double y = -h; y < s.height + h; y += h) {
        for (int i = 0; i < 6; i++) {
          final a = math.pi / 3 * i;
          final px = x + r * math.cos(a);
          final py = y + off + r * math.sin(a);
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
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            const Color(0xFF4DA8FF).withOpacity(0.09),
            const Color(0xFF4DA8FF).withOpacity(0.02),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BackgroundPainter old) => false;
}
