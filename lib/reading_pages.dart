import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'api.dart' show chineseLines, selectionAnchor;
import 'app_labels.dart';
import 'open_android_file.dart';
import 'reader_actions.dart';
import 'reader_curl.dart';

// Android leaves the first baseline in place when spreading the spare height across line gaps.
const _pageHeight = TextHeightBehavior(applyHeightToFirstAscent: false);

// SkParagraph can collapse leading spaces after a justified line break. Reserve
// one CJK advance per space in the painter only, keeping the selectable text intact.
class _Indent extends TextSpan {
  const _Indent({required super.text, required super.style});

  @override
  void build(ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    builder.pushStyle(style!.copyWith(color: Colors.transparent).getTextStyle(textScaler: textScaler));
    builder.addText('口' * text!.length);
    builder.pop();
  }
}

// Keep paragraph spacing in the line metrics without inserting characters into selections.
TextSpan readingSpan(String text, TextStyle style, double spacing, {
  TextRange? hit, TextStyle? hitStyle, TextStyle? indentStyle, Widget? Function(int)? inlineAt, int offset = 0,
}) {
  TextSpan plain(int start, int end, [TextStyle? extra]) {
    final value = text.substring(start, end);
    if (hit == null || hit.start >= end || hit.end <= start) return TextSpan(text: value, style: extra);
    final left = hit.start.clamp(start, end), right = hit.end.clamp(start, end);
    return TextSpan(style: extra, children: [
      TextSpan(text: text.substring(start, left)),
      TextSpan(text: text.substring(left, right),
          style: hitStyle ?? const TextStyle(color: Colors.black, backgroundColor: Color(0xffffdc72))),
      TextSpan(text: text.substring(right, end)),
    ]);
  }

  TextSpan part(int start, int end, [TextStyle? extra]) {
    if (inlineAt == null) return plain(start, end, extra);
    final children = <InlineSpan>[];
    var from = start;
    for (final match in '\ufffc'.allMatches(text, start)) {
      if (match.start >= end) break;
      final figure = inlineAt(offset + match.start);
      if (figure == null) continue;
      if (match.start > from) children.add(plain(from, match.start));
      children.add(WidgetSpan(alignment: PlaceholderAlignment.middle,
          child: SizedBox.square(dimension: style.fontSize ?? 14, child: figure)));
      from = match.end;
    }
    if (from == start) return plain(start, end, extra);
    if (from < end) children.add(plain(from, end));
    return TextSpan(style: extra, children: children);
  }

  if (!text.startsWith('　') && (!text.contains('\n') || (spacing == 0 && !text.contains('\n　')))) {
    return part(0, text.length, style);
  }
  final extra = TextStyle(height: (style.height ?? 1) + spacing / 10);
  final spans = <TextSpan>[];
  var start = 0;
  // Put the extra leading on the next paragraph, leaving the previous line at normal height.
  for (final line in RegExp(r'[^\n]*\n|[^\n]+').allMatches(text)) {
    if (text.startsWith('　', start)) {
      final indent = start;
      while (text.startsWith('　', start)) {
        start++;
      }
      spans.add(_Indent(text: text.substring(indent, start), style: indent == 0 ? indentStyle ?? style : extra));
    } else if (start > 0 && spacing != 0) {
      final end = start + line[0]!.characters.first.length;
      spans.add(part(start, end, extra));
      start = end;
    }
    if (start < line.end) spans.add(part(start, line.end));
    start = line.end;
  }
  return TextSpan(style: style, children: spans);
}

typedef ReadingMeasure = ({int start, double width, double ascent, bool hardBreak});

List<ReadingMeasure> measureReadingLines(
  String text, TextStyle style, TextDirection direction, TextScaler scaler, double width, {bool useZhLayout = false}
) {
  if (text.isEmpty || width <= 0) return const [];
  if (useZhLayout) return _chineseMeasures(text, style, direction, scaler, width);
  final builder = ui.ParagraphBuilder(style.getParagraphStyle(
    textAlign: TextAlign.start, textDirection: direction, textScaler: scaler,
  ));
  readingSpan(text, style, 0).build(builder, textScaler: scaler);
  final paragraph = builder.build()..layout(ui.ParagraphConstraints(width: width));
  try {
    final rows = <ReadingMeasure>[];
    // Hit-testing each line rescans the paragraph. Find the first UTF-16 offset
    // of each shaped line without guessing from the glyphs at its center.
    var start = 0;
    for (final line in paragraph.computeLineMetrics()) {
      if (rows.isNotEmpty) {
        var end = text.length;
        start++;
        while (start < end) {
          final at = (start + end) >> 1;
          if ((paragraph.getLineNumberAt(at) ?? line.lineNumber) < line.lineNumber) {
            start = at + 1;
          } else {
            end = at;
          }
        }
        if (start >= text.length) break;
      }
      rows.add((start: start, width: line.width, ascent: line.ascent, hardBreak: line.hardBreak));
    }
    return rows;
  } finally {
    paragraph.dispose();
  }
}

List<ReadingMeasure> _chineseMeasures(
  String text, TextStyle style, TextDirection direction, TextScaler scaler, double width,
) {
  // Measure an unwrapped paragraph with the same indent and fallback fonts as the page.
  // ZhLayout compares punctuation advances with 我 before permitting compression.
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: direction, textAlign: TextAlign.left));
  readingSpan('$text\n我', style, 0).build(builder, textScaler: scaler);
  final paragraph = builder.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
  try {
    final em = scaler.scale(style.fontSize ?? 14);
    double advance(int at) => paragraph.getGlyphInfoAt(at)?.graphemeClusterLayoutBounds.width ?? em;
    final chinese = advance(text.length + 1);
    final lines = paragraph.computeLineMetrics();
    final rows = <ReadingMeasure>[];
    for (final (i, part) in RegExp(r'([^\r\n]*)(\r\n?|\n|$)').allMatches(text).indexed) {
      if (part.start == text.length) break;
      final body = part[1]!;
      final ascent = i < lines.length ? lines[i].ascent : em;
      if (body.isEmpty) {
        rows.add((start: part.start, width: 0.0, ascent: ascent, hardBreak: true));
        continue;
      }
      final words = Int32List(body.length);
      final advances = Float32List(body.length);
      var count = 0, cursor = 0, indent = 0;
      for (final cluster in body.characters) {
        if (indent == count && cluster == '　') indent++;
        words[count] = cluster.length == 1 ? cluster.codeUnitAt(0) : ~cluster.length;
        advances[count] = advance(part.start + cursor);
        cursor += cluster.length;
        count++;
      }
      var start = 0;
      for (final row in chineseLines(words, advances, count, width, chinese, indent)) {
        if (row.end <= start) continue;
        rows.add((start: part.start + start, width: row.width, ascent: ascent,
            hardBreak: row.end == body.length && part[2]!.isNotEmpty));
        start = row.end;
      }
    }
    return rows;
  } finally {
    paragraph.dispose();
  }
}

typedef PositionedLine = ({Offset origin, TextSpan span});

extension on PositionedLine {
  // SkParagraph adds the leading half of the letter spacing only to the
  // first run. The indent has its own spacing, so the next run starts flush.
  double get paintLeft => span.children?.firstOrNull is _Indent ? 0 : origin.dx;
}

// Shape the visible column once. Keep hard breaks and indentation in the selectable UTF-16 text.
List<PositionedLine> readingLines(
  String text, TextStyle style, TextDirection direction, TextScaler scaler, double width, {
  required double fontHeight, required double spacing, required double extra, required bool heading,
  required bool justify, required bool continues, TextRange? hit, TextStyle? hitStyle,
  Widget? Function(int)? inlineAt, int offset = 0,
  double? fontAscent, bool useZhLayout = false,
}) {
  final base = style.copyWith(height: fontHeight);
  final lines = measureReadingLines(inlineAt == null ? text : text.replaceAll('\ufffc', '口'),
      base, direction, scaler, width, useZhLayout: useZhLayout);
  final em = scaler.scale(style.fontSize ?? 14);
  final result = <PositionedLine>[];
  var y = heading ? extra * em : 0.0;
  for (final (i, measured) in lines.indexed) {
    final start = measured.start;
    final end = i + 1 < lines.length ? lines[i + 1].start : text.length;
    final raw = text.substring(start, end);
    final hard = raw.endsWith('\n') || raw.endsWith('\r');
    final remaining = width - measured.width;
    var line = base;
    var x = 0.0;
    if ((justify && !hard && remaining > 0 && (end < text.length || continues)) ||
        (useZhLayout && remaining < 0)) {
      final words = raw.replaceFirst(RegExp(r'^　+'), '');
      final spaces = ' '.allMatches(words).length;
      if (spaces > 1 && remaining > 0) {
        line = base.copyWith(wordSpacing: (base.wordSpacing ?? 0) + remaining / spaces);
      } else {
        final gaps = words.characters.length - 1;
        if (gaps > 0) {
          final gap = remaining / gaps;
          line = base.copyWith(letterSpacing: (base.letterSpacing ?? 0) + gap);
          x = -gap / 2;
        }
      }
    }
    final selection = hit == null || hit.end <= start || hit.start >= end ? null : TextRange(
      start: (hit.start - start).clamp(0, raw.length), end: (hit.end - start).clamp(0, raw.length),
    );
    // TextLine.upTopBottom uses the main font's baseline even when a glyph uses a fallback font.
    final correction = fontAscent == null ? 0.0 : fontAscent * em - measured.ascent.roundToDouble();
    result.add((origin: Offset(x, y + correction), span: readingSpan(raw, line, 0,
        hit: selection, hitStyle: hitStyle, indentStyle: base, inlineAt: inlineAt, offset: offset + start)));
    y += em * ((style.height ?? 1) + extra + (hard ? spacing / 10 : 0));
  }
  return result;
}

enum ReaderSelection {
  replace('replace', '替换'),
  copy('copy', '复制'),
  bookmark('bookmark', '书签'),
  aloud('read_aloud', '朗读'),
  dictionary('dict', '字典'),
  search('search_content', '全文搜索'),
  browser('browser', '浏览器'),
  share('share', '分享');

  const ReaderSelection(this.key, this.label);
  final String key, label;
}

class _ReaderSelectionControls extends MaterialTextSelectionControls with TextSelectionHandleControls {
  _ReaderSelectionControls(this.color, this.start, this.end);
  final Color color;
  final String start, end;

  @override
  Size getHandleSize(double textLineHeight) => const Size.square(24);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) => switch (type) {
    TextSelectionHandleType.left => const Offset(24, 0),
    TextSelectionHandleType.right => Offset.zero,
    TextSelectionHandleType.collapsed => super.getHandleAnchor(type, textLineHeight),
  };

  @override
  Widget buildHandle(BuildContext context, TextSelectionHandleType type, double textHeight, [VoidCallback? onTap]) {
    if (type == TextSelectionHandleType.collapsed) return super.buildHandle(context, type, textHeight, onTap);
    final left = type == TextSelectionHandleType.left;
    return Semantics(label: left ? start : end, child: GestureDetector(
      behavior: HitTestBehavior.opaque, onTap: onTap,
      child: CustomPaint(size: const Size.square(24), painter: ReaderCursorPainter(left, color)),
    ));
  }
}

class ReadingPages extends StatefulWidget {
  const ReadingPages({
    super.key,
    required this.text,
    required this.starts,
    required this.page,
    required this.mode,
    required this.style,
    required this.paper,
    this.accent,
    required this.onPage,
    required this.onTap,
    required this.onSelection,
    this.onSelectionHold,
    this.expandTextMenu = false,
    this.useZhLayout = false,
    this.highlight,
    this.highlightStyle,
    this.columns,
    this.leading = const {},
    this.illustration,
    this.inlineAt,
    this.heading,
    this.gap = 0,
    this.columnWidth,
    this.fontHeight = 1,
    this.fontAscent,
    this.spacing = 0,
    this.selectText = true,
    this.noAnimScrollPage = false,
    this.optimizeRender = false,
    this.align = TextAlign.start,
  });
  final String text;
  final TextRange? highlight;
  final TextStyle? highlightStyle;
  final List<int> starts;
  final List<int>? columns;
  final Map<int, double> leading;
  final Widget? heading;
  final Widget? Function(int)? illustration, inlineAt;
  final bool selectText, noAnimScrollPage, optimizeRender;
  final double gap, spacing;
  final double? columnWidth;
  final double fontHeight;
  final double? fontAscent;
  final TextAlign align;
  final int page, mode;
  final TextStyle style;
  final Color paper;
  final Color? accent;
  final ValueChanged<int> onPage;
  final ValueChanged<Offset> onTap;
  final void Function(ReaderSelection, int, String) onSelection;
  final VoidCallback? onSelectionHold;
  final bool expandTextMenu, useZhLayout;

  TextSelectionControls _controls(BuildContext context) => _ReaderSelectionControls(
    accent ?? Theme.of(context).colorScheme.primary,
    context.label('select_start', '文本选择开始位置'), context.label('select_end', '文本选择结束位置'),
  );

  @override
  State<ReadingPages> createState() => _ReadingPagesState();
}

class _ReadingPagesState extends State<ReadingPages> {
  late final _textActions = androidTextActions();
  late final _scroll = PageController(initialPage: widget.page, keepPage: false);
  int? _from;
  Offset? _point;
  double _drag = 0;

  @override
  void didUpdateWidget(ReadingPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.starts != oldWidget.starts || widget.mode != oldWidget.mode) {
      _from = null;
    } else if (oldWidget.page != widget.page) {
      _from = oldWidget.page;
    }
    if (widget.mode == 4 && _scroll.hasClients && _scroll.page?.round() != widget.page) {
      final delta = widget.page - oldWidget.page;
      final height = _scroll.position.viewportDimension;
      final adjacent = delta.abs() == 1;
      var target = height * widget.page;
      // ScrollPageDelegate keeps a line of context on text pages. End pages must remain fully reachable.
      if (adjacent && widget.illustration == null && widget.page > 0 && widget.page < widget.starts.length - 1) {
        final line = MediaQuery.textScalerOf(context).scale(widget.style.fontSize ?? 14) * (widget.style.height ?? 1);
        target -= delta * line.clamp(0.0, height / 3);
      }
      if (!adjacent || widget.noAnimScrollPage || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<int> get _offsets => widget.columns ?? widget.starts;

  List<List<PositionedLine>> _spread(int page) {
    if (widget.columns == null) return [_lines(page)];
    return [_lines(page * 2), page * 2 + 1 < _offsets.length ? _lines(page * 2 + 1) : const []];
  }

  String _body(int index) {
    final starts = _offsets;
    return widget.text.substring(
      starts[index],
      index + 1 < starts.length ? starts[index + 1] : widget.text.length,
    );
  }

  List<PositionedLine> _lines(int index) {
    final hit = widget.highlight;
    final offset = _offsets[index];
    final selected = hit == null ? null : TextRange(start: (hit.start - offset).clamp(0, widget.text.length),
        end: (hit.end - offset).clamp(0, widget.text.length));
    final width = widget.columnWidth;
    if (width == null || width <= 0) {
      return [(origin: Offset.zero, span: readingSpan(_body(index), widget.style, widget.spacing,
          hit: selected, hitStyle: widget.highlightStyle))];
    }
    return readingLines(_body(index), widget.style, Directionality.of(context), MediaQuery.textScalerOf(context), width,
        fontHeight: widget.fontHeight, spacing: widget.spacing, extra: widget.leading[offset] ?? 0,
        heading: index == 0 && widget.heading != null, justify: widget.align == TextAlign.justify,
        continues: index + 1 < _offsets.length && widget.illustration?.call(index + 1) == null,
        hit: selected, hitStyle: widget.highlightStyle, inlineAt: widget.inlineAt, offset: offset, fontAscent: widget.fontAscent,
        useZhLayout: widget.useZhLayout);
  }

  Widget _page(int index) {
    if (widget.columns == null) return _column(index);
    final first = index * 2;
    final paired = first + 1 < _offsets.length;
    final row = Row(
      textDirection: TextDirection.ltr,
      children: [
        Expanded(child: _column(first, paired: paired)),
        SizedBox(width: widget.gap),
        Expanded(child: paired ? _column(first + 1, paired: true) : const SizedBox()),
      ],
    );
    if (!paired || !widget.selectText) return row;
    return _SpreadSelection(key: ValueKey(index), reader: widget, offset: _offsets[first], gestures: _gestures, child: row);
  }

  Widget _column(int index, {bool paired = false}) {
    final image = widget.illustration?.call(index);
    final heading = index == 0 ? widget.heading : null;
    if (_body(index).isEmpty) {
      if (image != null && heading == null) return Align(alignment: Alignment.topCenter, child: image);
      if (heading != null && image == null) return Center(child: heading);
    }
    final lines = _lines(index);
    final fixed = widget.columnWidth != null;
    Widget text = fixed ? ClipRect(
      key: ValueKey(index),
      child: Stack(fit: StackFit.expand, children: [
        for (final line in lines)
          Positioned(left: line.paintLeft, top: line.origin.dy, right: 2 * line.origin.dx - line.paintLeft,
            child: Text.rich(line.span, style: widget.style, softWrap: false, maxLines: 1, overflow: TextOverflow.visible)),
      ]),
    ) : ClipRect(
      key: ValueKey(index),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: double.infinity,
          child: paired && widget.selectText
              ? Text.rich(lines.single.span, style: widget.style, textAlign: widget.align, textHeightBehavior: _pageHeight)
              : SelectableText.rich(
                  lines.single.span,
                  selectionControls: widget._controls(context),
                  enableInteractiveSelection: widget.selectText,
                  style: widget.style,
                  textAlign: widget.align,
                  textHeightBehavior: _pageHeight,
                  onTap: _tap,
                  contextMenuBuilder: (dialog, editable) => _toolbar(
                    editable.context, widget, _offsets[index], editable.textEditingValue.selection,
                    editable.contextMenuAnchors, editable.contextMenuButtonItems, editable.hideToolbar,
                  ),
                ),
        ),
      ),
    );
    if (widget.optimizeRender) text = RepaintBoundary(child: text);
    if (fixed && !paired && widget.selectText) {
      text = _SpreadSelection(key: ValueKey(index), reader: widget, offset: _offsets[index], gestures: _gestures, child: text);
    }
    if (image == null && heading == null) return text;
    return Column(children: [
      if (heading != null) SelectionContainer.disabled(child: heading),
      ?image,
      Expanded(child: text),
    ]);
  }

  void _tap() {
    final point = _point;
    _point = null;
    if (point != null) widget.onTap(point);
  }

  // The innermost detector wins short taps and turns. SelectionArea still handles long presses.
  Widget _gestures(Widget child, [SelectionListenerNotifier? selection]) => Builder(builder: (inner) {
    bool selected() {
      final range = selection?.selection.range;
      return range != null && range.startOffset != range.endOffset;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (selected()) {
          inner.findAncestorStateOfType<SelectionAreaState>()?.selectableRegion.clearSelection();
        } else {
          _tap();
        }
      },
      onHorizontalDragStart: (_) => _drag = 0,
      onHorizontalDragUpdate: (event) => _drag += event.delta.dx,
      onHorizontalDragEnd: (event) {
        if (selected()) return;
        final speed = event.primaryVelocity ?? 0;
        if (speed.abs() > 50 || _drag.abs() > context.size!.width / 4) {
          final delta = speed.abs() > 50 ? speed : _drag;
          widget.onPage(widget.page + (delta < 0 ? 1 : -1));
        }
      },
      child: child,
    );
  });

  Widget _view() {
    if (widget.mode == 4) {
      return PageView.builder(
        controller: _scroll,
        scrollDirection: Axis.vertical,
        pageSnapping: false,
        onPageChanged: widget.onPage,
        itemCount: widget.starts.length,
        itemBuilder: (_, index) => _page(index),
      );
    }
    final page = widget.page;
    final from = _from;
    if (widget.mode == 0 || from == null || MediaQuery.disableAnimationsOf(context)) return _page(page);
    final forward = page > from;
    late final before = _spread(from);
    late final after = _spread(page);
    late final previous = _page(from);
    return TweenAnimationBuilder<double>(
      key: ValueKey((from, page, widget.mode)),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: widget.mode == 3 ? 340 : 200),
      curve: Curves.easeInOut,
      child: _page(page),
      builder: (context, t, child) {
        if (t >= 1) return child!;
        if (widget.mode == 3 && widget.illustration == null && widget.inlineAt == null &&
            (widget.heading == null || (from != 0 && page != 0))) {
          return CustomPaint(
            painter: _Turn(
              before,
              after,
              widget.gap,
              widget.align,
              forward,
              t,
              widget.paper,
              MediaQuery.textScalerOf(context),
              Directionality.of(context),
            ),
            size: Size.infinite,
          );
        }
        if (widget.mode == 5) {
          return Stack(
            fit: StackFit.expand,
            children: [
              forward ? child! : previous,
              FractionalTranslation(
                translation: Offset(forward ? -t : t - 1, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.paper,
                    boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black38)],
                  ),
                  child: forward ? previous : child,
                ),
              ),
            ],
          );
        }
        if (widget.mode == 2) {
          return ClipRect(
            child: FractionalTranslation(translation: Offset((forward ? 1 : -1) * (1 - t), 0), child: child),
          );
        }
        return Opacity(opacity: t, child: child);
      },
    );
  }

  @override
  Widget build(BuildContext context) => DefaultSelectionStyle.merge(
    selectionColor: Theme.of(context).brightness == Brightness.dark ? const Color(0x63686868) : const Color(0x63858585),
    child: Listener(
      onPointerDown: (event) => _point = event.localPosition,
      onPointerCancel: (_) => _point = null,
      child: _gestures(_view()),
    ),
  );
}

Widget _toolbar(
  BuildContext context, ReadingPages reader, int offset, TextRange? range, TextSelectionToolbarAnchors anchors,
  List<ContextMenuButtonItem> items, VoidCallback clear, {
  SelectableRegionState? region,
}) {
  if (range == null || !range.isValid || range.isCollapsed || offset + range.end > reader.text.length) {
    return const SizedBox.shrink();
  }
  final start = offset + range.start;
  final raw = reader.text.substring(start, offset + range.end).replaceAll('\ufffc', ' ');
  final resolved = context.findAncestorStateOfType<_ReadingPagesState>()?._textActions;
  final extra = resolved == null ? items.where((item) =>
      item.type == ContextMenuButtonType.custom && item.label != null && item.onPressed != null).toList()
      : [for (final action in resolved) ContextMenuButtonItem(label: action.label, onPressed: () async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          try {
            await processAndroidText(action, raw);
          } on FormatException catch (error) {
            if (messenger != null && messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(error.message)));
          }
        })];
  final dark = Theme.of(context).brightness == Brightness.dark;
  final expanded = reader.expandTextMenu;
  final ratio = MediaQuery.devicePixelRatioOf(context);
  final box = region?.context.findRenderObject() as RenderBox?;
  final points = region?.selectionEndpoints;
  final first = box?.localToGlobal(points!.first.point);
  final top = first == null ? anchors.primaryAnchor : first.translate(0, -region!.startGlyphHeight);
  // TextActionMenu anchors below the 24dp selection handles, not the glyphs.
  final bottom = first?.translate(0, 24) ?? top;
  final end = box?.localToGlobal(points!.last.point).translate(0, 24) ?? anchors.secondaryAnchor ?? bottom;
  final position = selectionAnchor(expanded, (top.dy * ratio).toInt(), (bottom.dy * ratio).toInt(), (end.dy * ratio).toInt());
  const actions = ReaderSelection.values;
  return ReaderActionCard(
    anchor: [top, bottom, end][position], above: position == 0, expanded: expanded,
    text: dark ? Colors.white : const Color(0xde000000), background: dark ? const Color(0xff1c2233) : Colors.white,
    more: context.label('more_menu', '更多菜单'),
    items: [for (final action in actions) context.label(action.key, action.label), for (final item in extra) item.label!],
    hold: reader.onSelectionHold,
    choose: (index) {
      if (index < actions.length) {
        clear();
        reader.onSelection(actions[index], start, raw);
      } else {
        extra[index - actions.length].onPressed!();
        clear();
      }
    },
  );
}

class _SpreadSelection extends StatefulWidget {
  const _SpreadSelection({super.key, required this.reader, required this.offset, required this.gestures, required this.child});
  final ReadingPages reader;
  final int offset;
  final Widget Function(Widget, SelectionListenerNotifier) gestures;
  final Widget child;

  @override
  State<_SpreadSelection> createState() => _SpreadSelectionState();
}

class _SpreadSelectionState extends State<_SpreadSelection> {
  final _selection = SelectionListenerNotifier();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    selectionControls: widget.reader._controls(context),
    contextMenuBuilder: (dialog, region) {
      final range = _selection.selection.range;
      return _toolbar(
        region.context, widget.reader, widget.offset,
        range == null ? null : TextSelection(baseOffset: range.startOffset, extentOffset: range.endOffset),
        region.contextMenuAnchors, region.contextMenuButtonItems, () {
          region.hideToolbar();
          region.clearSelection();
        }, region: region,
      );
    },
    child: SelectionListener(selectionNotifier: _selection, child: widget.gestures(widget.child, _selection)),
  );
}

class _Turn extends CustomPainter {
  _Turn(this.before, this.after, this.gap, this.align, this.forward, this.fraction, this.paper, this.scale, this.direction);
  final List<List<PositionedLine>> before, after;
  final double gap;
  final TextAlign align;
  final bool forward;
  final double fraction;
  final Color paper;
  final TextScaler scale;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    void draw(List<List<PositionedLine>> columns) {
      final width = columns.length == 1 ? size.width : (size.width - gap) / 2;
      for (final (index, lines) in columns.indexed) {
        for (final line in lines) {
          final painter = TextPainter(
            text: line.span, textScaler: scale, textDirection: direction,
            textAlign: align, maxLines: lines.length == 1 ? null : 1,
          )..layout(maxWidth: width - 2 * line.origin.dx);
          painter.paint(canvas, Offset(index * (width + gap) + line.paintLeft, line.origin.dy));
          painter.dispose();
        }
      }
    }

    final t = forward ? fraction : 1 - fraction;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    paintReaderCurl(
      canvas,
      size,
      1,
      {
        'width': size.width,
        'corner': [size.width, size.height],
        'forward': forward,
        'x': size.width * (.995 - 1.995 * t),
        'y': size.height * (.99 - .12 * (1 - t)),
      },
      paper,
      () => draw(before),
      () => draw(after),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Turn oldDelegate) => true;
}
