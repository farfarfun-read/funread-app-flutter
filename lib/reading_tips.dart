import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';

import 'reading_settings.dart';

bool showHeader(Map style, bool statusHidden) =>
    style['headerMode'] == 1 || (style['headerMode'] ?? 0) == 0 && statusHidden;

// view_book_page.xml uses a 12sp BatteryView with 3dp top/bottom padding.
double _tipHeight(TextScaler scaler) => (scaler.scale(12) * 17 / 12).roundToDouble() + 2 * 3;

// view_book_page.xml puts each 0.5dp separator outside the tip bar.
double _separator(Map style, bool header, double density) {
  if (!(style[header ? 'showHeaderLine' : 'showFooterLine'] ?? !header)) return 0;
  return (.5 * density).round().clamp(1, double.infinity) / density;
}

EdgeInsets readerInsets(Map style, Size size, bool custom, {double density = 1, TextScaler scaler = TextScaler.noScaling}) {
  double inset(String side) => readingInset(style, 'padding', side).toDouble();
  double space(String part) => _tipHeight(scaler) + readingInset(style, part, 'Top') + readingInset(style, part, 'Bottom') +
      _separator(style, part == 'headerPadding', density);
  final top = custom
      ? (showHeader(style, style['hideStatusBar'] == true) ? space('headerPadding') : 0.0) : 32.0;
  final bottom = custom ? (style['footerMode'] == 1 ? 0.0 : space('footerPadding')) : 32.0;
  final edges = EdgeInsets.fromLTRB(inset('Left'), top + inset('Top'), inset('Right'), bottom + inset('Bottom'));
  // Keep the reading surface usable when rotating a heavily padded layout.
  final x = edges.horizontal > size.width * .8 ? size.width * .8 / edges.horizontal : 1.0;
  final y = edges.vertical > size.height * .8 ? size.height * .8 / edges.vertical : 1.0;
  return EdgeInsets.fromLTRB(edges.left * x, edges.top * y, edges.right * x, edges.bottom * y);
}

class ReadingTips extends StatefulWidget {
  const ReadingTips({super.key, required this.style, required this.book, required this.chapter,
    required this.labels, required this.color, required this.statusHidden, this.fontFamily});

  final Map style;
  final String book, chapter;
  final List<String> labels;
  final Color color;
  final String? fontFamily;
  final bool statusHidden;

  @override
  State<ReadingTips> createState() => _ReadingTipsState();
}

class _ReadingTipsState extends State<ReadingTips> {
  Timer? _timer;
  int? _level;

  @override
  void initState() {
    super.initState();
    _update();
  }

  Future<void> _update() async {
    final values = tipSlots.entries.map((e) => widget.style[e.key] ?? e.value);
    if (!values.any(const {2, 3, 8, 9, 10}.contains)) return;
    if (values.any(const {3, 8, 9, 10}.contains)) {
      try {
        final level = await Battery().batteryLevel;
        _level = level >= 0 && level <= 100 ? level : null;
      } on Exception {
        _level = null;
      }
    }
    if (!mounted) return;
    setState(() {});
    _timer = Timer(Duration(seconds: 60 - DateTime.now().second), _update);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final text = (style['tipColor'] ?? 0) == 0 ? widget.color : Color(style['tipColor']);
    final now = DateTime.now();
    final time = "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
    final level = _level;
    final [chapters, pages, percent, combined] = widget.labels;
    final height = _tipHeight(MediaQuery.textScalerOf(context));
    Widget slot(String key) {
      final int id = style[key] ?? tipSlots[key];
      final battery = level == null ? '' : '$level%';
      final framed = id == 3 || id == 8;
      final value = switch (id) {
        1 => widget.chapter,
        2 => time,
        3 => level == null ? '' : '$level',
        4 => pages,
        5 => percent,
        6 => combined,
        7 => widget.book,
        8 => level == null ? time : '$time  $level',
        9 => '$time $battery',
        10 => battery,
        11 => chapters,
        _ => '',
      };
      if (value.isEmpty) return const SizedBox.shrink();
      final font = TextStyle(color: text, fontSize: framed ? 11 : 12, letterSpacing: 0,
          fontFamily: framed ? 'ReaderNumbers' : widget.fontFamily, height: 17 / 12);
      return CustomPaint(
        foregroundPainter: !framed || level == null ? null
            : _BatteryFrame(value, font, MediaQuery.textScalerOf(context)),
        child: Padding(padding: const EdgeInsets.fromLTRB(4, 3, 6, 3),
          child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: font)),
      );
    }

    Widget bar(String part) {
      final header = part == 'Header';
      final width = _separator(style, header, MediaQuery.devicePixelRatioOf(context));
      final line = BorderSide(color: switch (style['tipDividerColor'] ?? -1) {
        -1 => const Color(0x66666666),
        0 => widget.color,
        final value => Color(value),
      }, width: width);
      double inset(String side) => readingInset(style, '${part.toLowerCase()}Padding', side).toDouble();
      return Positioned(
        top: header ? 0 : null, bottom: header ? null : 0, left: 0, right: 0,
        height: height + inset('Top') + inset('Bottom') + width,
        child: Container(
          padding: EdgeInsets.fromLTRB(inset('Left'), inset('Top'), inset('Right'), inset('Bottom')),
          decoration: width > 0
              ? BoxDecoration(border: header ? Border(bottom: line) : Border(top: line)) : null,
          // The title uses all space left beside the trailing tip. The middle
          // tip is independently centered, even with unequal side labels.
          child: LayoutBuilder(builder: (_, bounds) => Stack(alignment: Alignment.center, children: [
            Row(children: [
              Expanded(child: Align(alignment: Alignment.centerLeft, child: slot('tip${part}Left'))),
              if ((style['tip${part}Right'] ?? tipSlots['tip${part}Right']) != 0)
                ConstrainedBox(constraints: BoxConstraints(maxWidth: bounds.maxWidth),
                  child: Padding(padding: const EdgeInsets.only(left: 3), child: slot('tip${part}Right'))),
            ]),
            slot('tip${part}Middle'),
          ])),
        ),
      );
    }

    return IgnorePointer(child: ExcludeSemantics(child: Stack(clipBehavior: Clip.none, children: [
      if (showHeader(style, widget.statusHidden)) bar('Header'),
      if (style['footerMode'] != 1) bar('Footer'),
    ])));
  }
}

class _BatteryFrame extends CustomPainter {
  const _BatteryFrame(this.value, this.font, this.scaler);
  final String value;
  final TextStyle font;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(text: TextSpan(text: value, style: font), textScaler: scaler,
        textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: (size.width - 10).clamp(0, double.infinity));
    try {
      if (painter.didExceedMaxLines) return;
      final digits = painter.getBoxesForSelection(TextSelection(
        baseOffset: value.lastIndexOf(' ') + 1, extentOffset: value.length,
      ));
      if (digits.isEmpty) return;
      final frame = Rect.fromLTRB(2 + digits.first.left, 2, 6 + digits.last.right, size.height - 2);
      final third = (frame.height / 3).floorToDouble();
      final paint = Paint()..color = font.color!..strokeWidth = 1..style = PaintingStyle.stroke;
      canvas.drawRect(frame, paint);
      paint.style = PaintingStyle.fill;
      canvas.drawRect(Rect.fromLTRB(frame.right, frame.top + third, frame.right + 2, frame.bottom - third), paint);
    } finally {
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_BatteryFrame oldDelegate) =>
      value != oldDelegate.value || font != oldDelegate.font || scaler != oldDelegate.scaler;
}
