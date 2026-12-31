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
      ..moveTo(w * .76, h * .22)
      ..lineTo(w * .47, h * .22)
      ..cubicTo(w * .18, h * .22, w * .10, h * .46, w * .43, h * .49)
      ..lineTo(w * .55, h * .51)
      ..cubicTo(w * .92, h * .55, w * .82, h * .80, w * .50, h * .80)
      ..lineTo(w * .10, h * .80);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w * .164
      ..color = color;
    canvas.drawPath(road, stroke);
    final arrow = Path()
      ..moveTo(w * .72, h * .05)
      ..lineTo(w * .94, h * .22)
      ..lineTo(w * .68, h * .39)
      ..close();
    canvas.drawPath(arrow, Paint()..color = color);

    // Dashed centre line.
    final dashed = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = math.max(1, w * 0.022)
      ..color = AppColors.black;

    for (final metric in road.computeMetrics()) {
      var distance = w * .04;
      while (distance < metric.length) {
        final end = math.min(distance + w * .069, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), dashed);
        distance += w * .115;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SRoadPainter oldDelegate) =>
      oldDelegate.color != color;
}
