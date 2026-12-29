import 'package:flutter/material.dart';

class CoverText extends CustomPainter {
  CoverText(this.name, this.author, this.accent);
  final String name;
  final String? author;
  final Color accent;
  static final _punctuation = RegExp(r'\p{P}+', unicode: true);

  @override
  void paint(Canvas canvas, Size size) {
    void draw(String text, bool title) {
      final letters = text.replaceAll(_punctuation, '').trim().runes.toList();
      var font = size.width / (title ? 6 : 10);
      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = font / 5
        ..color = Colors.white;
      final fill = Paint()..color = accent;
      final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: 1);
      void layout(String letter, Paint paint) {
        painter.text = TextSpan(text: letter, style: TextStyle(fontSize: font, foreground: paint,
          fontWeight: title ? FontWeight.bold : FontWeight.normal));
        painter.layout();
      }
      layout('M', fill);
      // Android advances by the typeface metrics even when individual glyphs need fallback fonts.
      var advance = painter.height;
      var x = size.width * (title ? .2 : .8);
      var y = title ? size.height * .2 :
        (size.height * .95 - letters.length * advance).clamp(size.height * .3, size.height).toDouble();
      for (var i = 0; i < letters.length; i++) {
        final letter = String.fromCharCode(letters[i]);
        for (final paint in [outline, fill]) {
          layout(letter, paint);
          final baseline = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
          painter.paint(canvas, Offset(x - painter.width / 2, y - baseline));
        }
        y += advance;
        if (!title && y > size.height * .95) break;
        if (title && y > size.height * .8) {
          x += font;
          if (x > size.width + font) break;
          font = size.width / 10;
          layout('M', fill);
          advance = painter.height;
          y = (size.height - (letters.length - i - 1) * advance) / 2;
        }
      }
      painter.dispose();
    }
    draw(name, true);
    if (author != null) draw(author!, false);
  }

  @override
  bool shouldRepaint(CoverText old) => old.name != name || old.author != author || old.accent != accent;
}
