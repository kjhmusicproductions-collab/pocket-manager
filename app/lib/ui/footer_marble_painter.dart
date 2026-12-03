import 'package:flutter/material.dart';

/// Quiet, deterministic mineral grain for the status/tips strip. It is drawn
/// beneath an opaque surface so text contrast does not depend on backdrop blur.
class FooterMarblePainter extends CustomPainter {
  const FooterMarblePainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final pale = Paint()..color = const Color(0x14E8DFD0);
    final warm = Paint()..color = const Color(0x12D6B17D);
    final vein = Paint()
      ..color = const Color(0x10C6B79F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;
    for (var i = 0; i < (size.width / 7).ceil(); i++) {
      final x = ((i * 137) % 997) / 997 * size.width;
      final y = ((i * 271 + 43) % 101) / 101 * size.height;
      canvas.drawCircle(
        Offset(x, y),
        i % 7 == 0 ? 0.9 : 0.45,
        i % 5 == 0 ? warm : pale,
      );
    }
    for (var n = 0; n < 3; n++) {
      final path = Path()
        ..moveTo(-20, size.height * (n + 1) / 4)
        ..cubicTo(
          size.width * 0.3,
          size.height * (n + 0.3) / 4,
          size.width * 0.62,
          size.height * (n + 1.8) / 4,
          size.width + 20,
          size.height * (n + 0.8) / 4,
        );
      canvas.drawPath(path, vein);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
