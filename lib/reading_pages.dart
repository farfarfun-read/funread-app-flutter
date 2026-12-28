import 'package:flutter/material.dart';

import 'reader_curl.dart';

class ReadingPages extends StatefulWidget {
  const ReadingPages({
    super.key,
    required this.text,
    required this.starts,
    required this.page,
    required this.mode,
    required this.style,
    required this.paper,
    required this.onPage,
    required this.onTap,
    required this.lookup,
    required this.mark,
    this.highlight,
    this.columns,
    this.illustration,
    this.heading,
    this.gap = 0,
    this.selectText = true,
    this.align = TextAlign.start,
  });
  final String text;
  final TextRange? highlight;
  final List<int> starts;
  final List<int>? columns;
  final Widget? heading;
  final Widget? Function(int)? illustration;
  final bool selectText;
  final double gap;
  final TextAlign align;
  final int page, mode;
  final TextStyle style;
  final Color paper;
  final ValueChanged<int> onPage;
  final ValueChanged<Offset> onTap;
  final ValueChanged<String> lookup;
  final void Function(int, String) mark;

  @override
  State<ReadingPages> createState() => _ReadingPagesState();
}

class _ReadingPagesState extends State<ReadingPages> {
  late final _scroll = PageController(initialPage: widget.page, keepPage: false);
  int? _from;
  Offset? _point;

  @override
  void didUpdateWidget(ReadingPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.starts != oldWidget.starts || widget.mode != oldWidget.mode) {
      _from = null;
    } else if (oldWidget.page != widget.page) {
      _from = oldWidget.page;
    }
    if (widget.mode == 4 && _scroll.hasClients && _scroll.page?.round() != widget.page) {
      _scroll.jumpToPage(widget.page);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<int> get _offsets => widget.columns ?? widget.starts;

  List<String> _spread(int page) {
    if (widget.columns == null) return [_body(page)];
    return [_body(page * 2), page * 2 + 1 < _offsets.length ? _body(page * 2 + 1) : ''];
  }

  String _body(int index) {
    final starts = _offsets;
    return widget.text.substring(
      starts[index],
      index + 1 < starts.length ? starts[index + 1] : widget.text.length,
    );
  }

  TextSpan _span(int index) {
    final text = _body(index);
    final hit = widget.highlight;
    if (hit == null) return TextSpan(text: text);
    final offset = _offsets[index];
    final start = (hit.start - offset).clamp(0, text.length);
    final end = (hit.end - offset).clamp(0, text.length);
    if (start >= end) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, start)),
        TextSpan(
          text: text.substring(start, end),
          style: const TextStyle(color: Colors.black, backgroundColor: Color(0xffffdc72)),
        ),
        TextSpan(text: text.substring(end)),
      ],
    );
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
    return _SpreadSelection(key: ValueKey(index), reader: widget, offset: _offsets[first], child: row);
  }

  Widget _column(int index, {bool paired = false}) {
    final image = widget.illustration?.call(_offsets[index]);
    final text = ClipRect(
      key: ValueKey(index),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: double.infinity,
          child: paired && widget.selectText
              ? Text.rich(_span(index), style: widget.style, textAlign: widget.align)
              : SelectableText.rich(
                  _span(index),
                  enableInteractiveSelection: widget.selectText,
                  style: widget.style,
                  textAlign: widget.align,
                  onTap: _tap,
                  contextMenuBuilder: (_, editable) => _toolbar(
                    widget, _offsets[index], editable.textEditingValue.selection,
                    editable.contextMenuAnchors, editable.contextMenuButtonItems, editable.hideToolbar,
                  ),
                ),
        ),
      ),
    );
    final heading = index == 0 ? widget.heading : null;
    if (image == null && heading == null) return text;
    return Column(children: [
      if (heading != null) SelectionContainer.disabled(child: heading),
      if (image != null) image,
      Expanded(child: text),
    ]);
  }

  void _tap() {
    final point = _point;
    _point = null;
    if (point != null) widget.onTap(point);
  }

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
    return TweenAnimationBuilder<double>(
      key: ValueKey((from, page, widget.mode)),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: widget.mode == 3 ? 340 : 200),
      curve: Curves.easeInOut,
      child: _page(page),
      builder: (context, t, child) {
        if (t >= 1) return child!;
        if (widget.mode == 3 && widget.illustration == null &&
            (widget.heading == null || (from != 0 && page != 0))) {
          return CustomPaint(
            painter: _Turn(
              _spread(from),
              _spread(page),
              widget.gap,
              widget.align,
              forward,
              t,
              widget.style,
              widget.paper,
              MediaQuery.textScalerOf(context),
              Directionality.of(context),
            ),
            size: Size.infinite,
          );
        }
        if (widget.mode == 5) {
          final previous = _page(from);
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
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _point = event.localPosition,
    onPointerCancel: (_) => _point = null,
    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _tap, child: _view()),
  );
}

Widget _toolbar(
  ReadingPages reader, int offset, TextRange? range, TextSelectionToolbarAnchors anchors,
  List<ContextMenuButtonItem> items, VoidCallback hide,
) {
  final start = offset + (range?.start ?? 0);
  final raw = range != null && range.isValid ? reader.text.substring(start, offset + range.end) : '';
  final word = raw.trim();
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: anchors,
    buttonItems: [
      ...items,
      if (word.isNotEmpty && word.length <= 128)
        ContextMenuButtonItem(label: '查词', onPressed: () {
          hide();
          reader.lookup(word);
        }),
      if (word.isNotEmpty)
        ContextMenuButtonItem(label: '添加书签', onPressed: () {
          hide();
          reader.mark(start + raw.indexOf(word), word);
        }),
    ],
  );
}

class _SpreadSelection extends StatefulWidget {
  const _SpreadSelection({super.key, required this.reader, required this.offset, required this.child});
  final ReadingPages reader;
  final int offset;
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
    contextMenuBuilder: (_, region) {
      final range = _selection.selection.range;
      return _toolbar(
        widget.reader, widget.offset,
        range == null ? null : TextSelection(baseOffset: range.startOffset, extentOffset: range.endOffset),
        region.contextMenuAnchors, region.contextMenuButtonItems, region.hideToolbar,
      );
    },
    child: SelectionListener(selectionNotifier: _selection, child: widget.child),
  );
}

class _Turn extends CustomPainter {
  _Turn(this.before, this.after, this.gap, this.align, this.forward, this.fraction, this.style, this.paper, this.scale, this.direction);
  final List<String> before, after;
  final double gap;
  final TextAlign align;
  final bool forward;
  final double fraction;
  final TextStyle style;
  final Color paper;
  final TextScaler scale;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    void draw(List<String> columns) {
      final width = columns.length == 1 ? size.width : (size.width - gap) / 2;
      for (final (index, value) in columns.indexed) {
        final painter = TextPainter(
          text: TextSpan(text: value, style: style),
          textScaler: scale,
          textDirection: direction,
          textAlign: align,
        )..layout(minWidth: width, maxWidth: width);
        painter.paint(canvas, Offset(index * (width + gap), 0));
        painter.dispose();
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
