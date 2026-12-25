import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ReaderSurface extends StatefulWidget {
  const ReaderSurface({super.key});

  @override
  State<ReaderSurface> createState() => _ReaderSurfaceState();
}

class _ReaderSurfaceState extends State<ReaderSurface> {
  static const _channel = MethodChannel('funread/readerSurface');
  Map? _frame;
  int _font = 0;
  String? _family;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'frame') return;
      final data = call.arguments as Map;
      final font = data['font'] as int;
      setState(() => _frame = data);
      if (font == _font) return;
      _font = font;
      _family = null;
      if (font == 0) return;
      try {
        final bytes = await _channel.invokeMethod<Uint8List>('font', font);
        if (bytes == null || !mounted || _font != font) return;
        final family = 'ReaderFont$font';
        final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        if (mounted && _font == font) setState(() => _family = family);
      } on PlatformException catch (error) {
        debugPrint('Reader font unavailable ${error.code}');
      }
    });
    _channel.invokeMethod<void>('ready');
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _frame;
    if (data == null) return const SizedBox.expand();
    final family = _family ?? switch (data['system']) {
      1 => 'serif', 2 => 'monospace', _ => 'sans-serif',
    };
    return CustomPaint(painter: ReaderTextPainter(data, family, MediaQuery.devicePixelRatioOf(context)),
      child: const SizedBox.expand());
  }
}

class ReaderTextPainter extends CustomPainter {
  const ReaderTextPainter(this.data, this.family, this.scale);
  final Map data;
  final String family;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final clip = data['clip'] as List;
    final selection = Paint()..color = Color(data['selection']);
    final underline = Paint()..color = Color(data['color']);
    final stroke = (data['stroke'] as num).toDouble();
    final glyphs = <(String, bool, bool), ui.Paragraph>{};
    // The layout engine and the selection cursors use physical pixels.
    canvas.save();
    canvas.scale(1 / scale);
    canvas.translate((data['x'] as int).toDouble(), (data['y'] as int).toDouble());
    canvas.clipRect(Rect.fromLTRB(clip[0], clip[1], clip[2], clip[3]));
    for (final line in data['lines'] as List) {
      final title = line['title'] == true;
      final style = data[title ? 'title' : 'body'];
      final weight = ((style['weight'] as int) ~/ 100 - 1).clamp(0, 8);
      final top = line['top'] as double;
      final bottom = line['bottom'] as double;
      final base = line['base'] as double;
      final shift = data['halfSpacing'] == true ? (style['spacing'] as double) / 2 : 0.0;
      final runs = line['runs'] as List;
      final positions = line['positions'] as List;
      for (var i = 0; i < runs.length; i++) {
        final left = positions[3 * i] as double;
        final right = positions[3 * i + 1] as double;
        final flags = (positions[3 * i + 2] as double).toInt();
        final accent = flags & 2 != 0;
        final text = runs[i] as String;
        if (text.trim().isNotEmpty) {
          final glyph = glyphs.putIfAbsent((text, title, accent), () {
            final builder = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.ltr))
              ..pushStyle(ui.TextStyle(fontFamily: family, fontSize: style['size'],
                fontWeight: FontWeight.values[weight], color: Color(data[accent ? 'accent' : 'color'])))
              ..addText(text);
            return builder.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
          });
          canvas.drawParagraph(glyph, Offset(left + shift, base - glyph.alphabeticBaseline));
        }
        if (flags & 1 != 0) canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), selection);
      }
      if (line['ink'] == true || line['underline'] == true) {
        final y = bottom - stroke;
        underline.strokeWidth = line['ink'] == true ? stroke : 0;
        canvas.drawLine(Offset(line['left'], y), Offset(line['right'], y), underline);
      }
    }
    canvas.restore();
    for (final glyph in glyphs.values) {
      glyph.dispose();
    }
  }

  @override
  bool shouldRepaint(ReaderTextPainter oldDelegate) =>
      data != oldDelegate.data || family != oldDelegate.family || scale != oldDelegate.scale;
}
