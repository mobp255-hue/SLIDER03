import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// The SLIDE mark: an S-shaped road with a dashed centre line. Drawn in code so
/// it stays crisp at any size and never depends on a raster asset.
class SlideLogo extends StatelessWidget {
  const SlideLogo({
    super.key,
    this.size = 40,
    this.showWordmark = false,
    this.color = AppColors.lime,
  });

  final double size;
  final bool showWordmark;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _SRoadPainter(color)),
    );
    if (!showWordmark) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(width: size * 0.28),
        Text(
          'SLIDE',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: size * 0.52,
            fontWeight: FontWeight.w800,
            letterSpacing: size * 0.06,
            color: AppColors.white,
          ),
        ),
      ],
    );
  }
}

class _SRoadPainter extends CustomPainter {
  _SRoadPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final road = Path()
      ..moveTo(w * 0.70, h * 0.14)
      ..cubicTo(w * 0.34, h * 0.14, w * 0.20, h * 0.30, w * 0.20, h * 0.44)
      ..cubicTo(w * 0.20, h * 0.58, w * 0.42, h * 0.60, w * 0.56, h * 0.66)
      ..cubicTo(w * 0.70, h * 0.72, w * 0.78, h * 0.78, w * 0.78, h * 0.86);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w * 0.17
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color, color.withValues(alpha: 0.72)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(road, stroke);

    // Dashed centre line.
    final dashed = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1, w * 0.022)
      ..color = AppColors.white.withValues(alpha: 0.9);

    for (final metric in road.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + metric.length * 0.055, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), dashed);
        distance += metric.length * 0.105;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SRoadPainter oldDelegate) =>
      oldDelegate.color != color;
}
