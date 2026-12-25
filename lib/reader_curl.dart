import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

void paintReaderCurl(Canvas canvas, Size size, double scale, Map turn, Color paper,
    VoidCallback current, VoidCallback neighbor) {
  final values = (turn['curl'] as List).cast<double>();
  final forward = turn['forward'] == true;
  final front = forward ? current : neighbor;
  final back = forward ? neighbor : current;
  // A touch exactly on a corner produces singular intersections in the original geometry.
  if (values.length != 23 || values.any((v) => !v.isFinite)) {
    current();
    return;
  }
  Offset point(int at) => Offset(values[at], values[at + 1]) / scale;
  final corner = Offset(turn['corner'][0] / scale, turn['corner'][1] / scale);
  final inverted = (corner.dx == 0) != (corner.dy == 0);
  final touch = point(0);
  final a = point(3);
  final b = point(5);
  final c = point(7);
  final d = point(9);
  final e = point(11);
  final f = point(13);
  final g = point(15);
  final h = point(17);
  final diagonal = size.bottomRight(Offset.zero).distance;
  final fold = Path()
    ..moveTo(a.dx, a.dy)
    ..quadraticBezierTo(c.dx, c.dy, e.dx, e.dy)
    ..lineTo(touch.dx, touch.dy)
    ..lineTo(f.dx, f.dy)
    ..quadraticBezierTo(d.dx, d.dy, b.dx, b.dy)
    ..lineTo(corner.dx, corner.dy)
    ..close();
  final outside = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addPath(fold, Offset.zero);
  final angle = math.atan2(c.dx - corner.dx, d.dy - corner.dy);
  void rotate(Offset center, double radians) {
    canvas.translate(center.dx, center.dy);
    canvas.rotate(radians);
    canvas.translate(-center.dx, -center.dy);
  }
  void shade(Rect rect, Color from, Color to, {bool vertical = false}) {
    if (rect.isEmpty) return;
    final colors = inverted ? [from, to] : [to, from];
    final gradient = ui.Gradient.linear(rect.topLeft, vertical ? rect.bottomLeft : rect.topRight, colors);
    canvas.drawRect(rect, Paint()..shader = gradient);
  }

  canvas.save();
  canvas.clipPath(outside);
  front();
  canvas.restore();

  canvas.save();
  canvas.clipPath(fold);
  canvas.clipPath(Path()..addPolygon([a, g, h, b, corner], true));
  back();
  rotate(a, angle);
  final width = values[2] / (4 * scale);
  shade(Rect.fromLTWH(inverted ? a.dx : a.dx - width, a.dy, width, diagonal),
    const Color(0xff111111), const Color(0x00111111));
  canvas.restore();

  final strip = 25 / scale;
  final theta = math.pi / 4 - math.atan2(inverted ? c.dy - touch.dy : touch.dy - c.dy, touch.dx - c.dx);
  final apex = touch + Offset(math.cos(theta), math.sin(theta) * (inverted ? 1 : -1)) * (strip * 1.414);
  for (final vertical in [false, true]) {
    final control = vertical ? d : c;
    canvas.save();
    canvas.clipPath(outside);
    canvas.clipPath(Path()..addPolygon([apex, touch, control, vertical ? b : a], true));
    rotate(control, vertical ? math.atan2(d.dy - touch.dy, d.dx - touch.dx)
        : math.atan2(touch.dx - c.dx, c.dy - touch.dy));
    final thickness = inverted ? strip : strip + 1 / scale;
    final depth = Offset(d.dx, d.dy < 0 ? d.dy - size.height : d.dy).distance;
    final rect = vertical
        ? Rect.fromLTRB(depth > diagonal ? d.dx - strip - depth : d.dx - diagonal,
            inverted ? d.dy : d.dy - strip, depth > diagonal ? d.dx + diagonal - depth : d.dx,
            (inverted ? d.dy : d.dy - strip) + thickness)
        : Rect.fromLTWH(inverted ? c.dx : c.dx - strip, c.dy - diagonal, thickness, diagonal);
    shade(rect, const Color(0x80111111), const Color(0x00111111), vertical: vertical);
    canvas.restore();
  }

  canvas.save();
  canvas.clipPath(fold);
  canvas.clipPath(Path()..addPolygon([h, g, e, touch, f], true));
  canvas.drawColor(paper, BlendMode.srcOver);
  canvas.save();
  canvas.translate(c.dx, c.dy);
  final reflection = Matrix4.identity()
    ..setEntry(0, 0, values[20])
    ..setEntry(0, 1, values[21])
    ..setEntry(1, 0, values[21])
    ..setEntry(1, 1, values[22]);
  canvas.transform(reflection.storage);
  canvas.translate(-c.dx, -c.dy);
  front();
  canvas.restore();
  rotate(a, angle);
  final edge = values[19] / scale;
  shade(Rect.fromLTWH(a.dx - (inverted ? 0 : edge) - 1 / scale, a.dy, edge + 2 / scale, diagonal),
    const Color(0x00333333), const Color(0xb0333333));
  canvas.restore();
}
