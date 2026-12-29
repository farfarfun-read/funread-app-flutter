import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';

import 'reading_settings.dart';

bool showHeader(Map style, bool statusHidden) =>
    style['headerMode'] == 1 || (style['headerMode'] ?? 0) == 0 && statusHidden;

// view_book_page.xml uses a 12sp BatteryView with 3dp top/bottom padding.
const _tipHeight = 17.0 + 2 * 3;

// view_book_page.xml puts each 0.5dp separator outside the tip bar.
double _separator(Map style, bool header, double density) {
  if (!(style[header ? 'showHeaderLine' : 'showFooterLine'] ?? !header)) return 0;
  return (.5 * density).round().clamp(1, double.infinity) / density;
}

EdgeInsets readerInsets(Map style, Size size, bool custom, {double density = 1}) {
  double inset(String side) => readingInset(style, 'padding', side).toDouble();
  double space(String part) => _tipHeight + readingInset(style, part, 'Top') + readingInset(style, part, 'Bottom') +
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
    required this.labels, required this.color, required this.statusHidden});

  final Map style;
  final String book, chapter;
  final List<String> labels;
  final Color color;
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
    Widget slot(String key, MainAxisAlignment align) {
      final int id = style[key] ?? tipSlots[key];
      final battery = level == null ? '' : '$level%';
      final value = switch (id) {
        1 => widget.chapter,
        2 || 8 => time,
        4 => pages,
        5 => percent,
        6 => combined,
        7 => widget.book,
        9 => '$time $battery',
        10 => battery,
        11 => chapters,
        _ => '',
      };
      return Expanded(child: Row(
        mainAxisAlignment: align,
        children: [
          if (value.isNotEmpty) Flexible(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: text, fontSize: 12))),
          if ((id == 3 || id == 8) && level != null)
            SizedBox(width: 24, height: 12, child: DecoratedBox(
              decoration: BoxDecoration(border: Border.all(color: text)),
              child: Padding(padding: const EdgeInsets.all(2), child: FractionallySizedBox(
                alignment: Alignment.centerLeft, widthFactor: level / 100, child: ColoredBox(color: text),
              )),
            )),
        ],
      ));
    }

    Widget bar(String part) {
      final header = part == 'Header';
      final width = _separator(style, header, MediaQuery.devicePixelRatioOf(context));
      final line = BorderSide(color: switch (style['tipDividerColor'] ?? -1) {
        -1 => Theme.of(context).dividerColor,
        0 => widget.color,
        final value => Color(value),
      }, width: width);
      double inset(String side) => readingInset(style, '${part.toLowerCase()}Padding', side).toDouble();
      return Positioned(
        top: header ? 0 : null, bottom: header ? null : 0, left: 0, right: 0,
        height: _tipHeight + inset('Top') + inset('Bottom') + width,
        child: Container(
          padding: EdgeInsets.fromLTRB(inset('Left') + 4, inset('Top') + 3, inset('Right') + 6, inset('Bottom') + 3),
          decoration: width > 0
              ? BoxDecoration(border: header ? Border(bottom: line) : Border(top: line)) : null,
          child: Row(children: [
            slot('tip${part}Left', MainAxisAlignment.start),
            slot('tip${part}Middle', MainAxisAlignment.center),
            slot('tip${part}Right', MainAxisAlignment.end),
          ]),
        ),
      );
    }

    return IgnorePointer(child: ExcludeSemantics(child: Stack(clipBehavior: Clip.none, children: [
      if (showHeader(style, widget.statusHidden)) bar('Header'),
      if (style['footerMode'] != 1) bar('Footer'),
    ])));
  }
}
