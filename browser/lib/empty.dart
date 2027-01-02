import 'dart:math' as math;

import 'package:flutter/material.dart';

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {required this.night, this.width = 160, super.key});

  final String message;
  final bool night;
  final double width;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(primary: false,
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: SizedBox(width: double.infinity, child: Column(children: [
      CustomPaint(size: Size(width, width * 86 / 79), painter: _EmptyBox(night)),
      const SizedBox(height: 20),
      Text(message, textAlign: TextAlign.center,
        style: TextStyle(color: Color(night ? 0xffa3a6ad : 0xff909399), fontSize: 14, height: 20/14)),
    ])));
}

// Adapted from Element Plus 2.8.5 ImgEmpty (MIT, see web/COPYRIGHT-ElementPlus.txt).
class _EmptyBox extends CustomPainter {
  const _EmptyBox(this.night);
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = night
      ? const [0xff4b4b52, 0xff36383d, 0xff1e1e20, 0xff262629, 0xff202124, 0xff212224, 0xff1b1c1f, 0xff1c1d1f, 0xff18181a]
      : const [0xfffcfcfd, 0xfff8f9fb, 0xfff7f8fc, 0xffeeeff3, 0xffedeef2, 0xffe9ebef, 0xffe5e7e9, 0xffe0e3e9, 0xffd5d7de];
    Color color(int index) => Color(colors[index - 1]);
    Paint fill(int index) => Paint()..color = color(index);
    void quad(int index, Offset a, Offset b, Offset c, Offset d) =>
        canvas.drawPath(Path()..addPolygon([a, b, c, d], true), fill(index));
    void gradient(Rect rect, Alignment start, int endColor) {
      final shader = LinearGradient(begin: start, end: -start, colors: [color(1), color(endColor)]).createShader(rect);
      canvas.drawRect(rect, Paint()..shader = shader);
    }

    canvas.save();
    canvas.scale(size.width / 79, size.height / 86);
    canvas.drawPath(Path()..moveTo(39.5, 86)
      ..cubicTo(61.315, 86, 79, 83.911, 79, 81.333)
      ..cubicTo(79, 78.756, 57.315, 78, 35.5, 78)
      ..cubicTo(13.685, 78, 0, 78.756, 0, 81.333)
      ..cubicTo(0, 83.911, 17.685, 86, 39.5, 86), fill(3));
    quad(7, const Offset(13, 45), const Offset(53, 45), const Offset(42, 58), const Offset(2, 58));

    canvas.save();
    canvas.translate(34.5, 31.5);
    canvas.scale(-1, 1);
    canvas.rotate(-25 * math.pi / 180);
    canvas.translate(-27.5, -21.5);
    quad(7, const Offset(0, 7), const Offset(18, 7), const Offset(23, 3), const Offset(5, 3));
    canvas.drawRect(const Rect.fromLTWH(0, 7, 38, 36), fill(5));
    gradient(const Rect.fromLTWH(38, 7, 17, 36), const Alignment(.222994, -1), 4);
    quad(2, const Offset(55, 7), const Offset(38, 7), const Offset(24, 0), const Offset(41, 0));
    canvas.restore();

    gradient(const Rect.fromLTWH(13, 45, 40, 36), const Alignment(-1, -.81), 6);
    canvas.drawRect(const Rect.fromLTWH(53, 45, 17, 36), fill(8));
    quad(9, const Offset(70, 45), const Offset(53, 45), const Offset(57, 63), const Offset(70, 61.5));
    quad(2, const Offset(70, 45), const Offset(53, 45), const Offset(62, 58), const Offset(79, 58));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EmptyBox oldDelegate) => oldDelegate.night != night;
}
