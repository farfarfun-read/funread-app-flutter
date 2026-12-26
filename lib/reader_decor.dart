import 'dart:ui' as ui;

import 'package:flutter/material.dart';

// Convert the body insets and bottom-relative footer origins once per incoming page.
void layoutReaderDecor(Map decor) {
  final tags = (decor['layout'] as List).cast<int>();
  final frame = (decor['frame'] as List).cast<int>();
  final padding = (decor['padding'] as List).cast<int>();
  final width = decor['width'] as int;
  final height = decor['height'] as int;
  final left = decor['left'] as int;
  final bottom = height - frame[2];
  decor['rules'] = [
    if (frame[1] > frame[0]) [left, frame[0], left + width, frame[1], decor['divider']],
    if (frame[3] > 0) [left, bottom, left + width, bottom + frame[3], decor['divider']],
  ];
  decor['gap'] = padding[4] + padding[5] + padding[6];
  final slots = <Map>[];
  for (var index = 0; index < 6; index++) {
    final row = index ~/ 3;
    final tag = tags[index];
    if (tag <= 0 || tags[6 + row] == 0) continue;
    final at = 5 + index * 4;
    final battery = (frame[4] >> index) & 1;
    final top = (row == 0 ? 0 : height) + frame[at + 1];
    final x = left + padding[2 * row] + padding[5];
    final available = left + width - padding[2 * row + 1] - padding[6] - x;
    slots.add({
      'index': index, 'value': decor['labels'][tag], 'battery': battery != 0,
      'size': decor['sizes'][battery], 'color': decor['color'], 'x': x, 'top': top,
      'base': top + frame[at + 2], 'bottom': top + frame[at + 3],
      'width': available < 0 ? 0 : available,
    });
  }
  decor['slots'] = slots;
}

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
