import 'dart:ui' as ui;

import 'package:flutter/material.dart';

void paintReaderDecor(Canvas canvas, Size size, Map decor, String family, ui.Image? background) {
  final paper = Paint()..color = Color(decor['paper']);
  canvas.drawRect(Offset.zero & size, paper);
  if (background != null) {
    final source = Rect.fromLTWH(0, 0, background.width.toDouble(), background.height.toDouble());
    paper.color = Colors.white.withAlpha(decor['opacity']);
    canvas.drawImageRect(background, source, Offset.zero & size, paper);
  }
  for (final rule in decor['rules'] as List) {
    paper.color = Color(rule[4]);
    canvas.drawRect(Rect.fromLTRB(rule[0].toDouble(), rule[1].toDouble(),
      rule[2].toDouble(), rule[3].toDouble()), paper);
  }
  // Measure the trailing label before constraining the title. The middle
  // label stays centered in its own row, regardless of the title length.
  final reserved = [0.0, 0.0];
  for (final slot in (decor['slots'] as List).reversed) {
    final index = slot['index'] as int;
    final column = index % 3;
    final row = index ~/ 3;
    final available = (slot['width'] as int).toDouble();
    final width = available - (column == 0 ? reserved[row] : 0);
    final text = slot['value'] as String;
    if (width <= 0 || text.isEmpty) continue;
    final battery = slot['battery'] == true;
    final color = Color(slot['color']);
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
      textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…',
    ))
      ..pushStyle(ui.TextStyle(color: color, fontFamily: battery ? 'ReaderNumbers' : family,
        fontSize: slot['size']))
      ..addText(text);
    final paragraph = builder.build()..layout(ui.ParagraphConstraints(width: width));
    final measured = paragraph.maxIntrinsicWidth.ceilToDouble().clamp(0.0, width).toDouble();
    if (column == 2) reserved[row] = measured + (decor['gap'] as int);
    final x = (slot['x'] as int).toDouble() + ((available - measured) * column / 2).roundToDouble();
    final y = (slot['base'] as int) - paragraph.alphabeticBaseline;
    canvas.drawParagraph(paragraph, Offset(x, y));
    if (battery) {
      final boxes = paragraph.getBoxesForRange(text.lastIndexOf(' ') + 1, text.length);
      if (boxes.isNotEmpty) {
        final inset = (decor['inset'] as int).toDouble();
        final frame = Rect.fromLTRB(x + boxes.first.left - inset, slot['top'] + inset,
          x + boxes.last.right + inset, slot['bottom'] - inset);
        final third = (frame.height / 3).floorToDouble();
        final paint = Paint()
          ..color = color
          ..strokeWidth = decor['border']
          ..style = PaintingStyle.stroke;
        canvas.drawRect(frame, paint);
        paint.style = PaintingStyle.fill;
        canvas.drawRect(Rect.fromLTRB(frame.right, frame.top + third, frame.right + inset, frame.bottom - third), paint);
      }
    }
    paragraph.dispose();
  }
}
