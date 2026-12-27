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
  });
  final String text;
  final TextRange? highlight;
  final List<int> starts;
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

  String _body(int index) {
    final starts = widget.starts;
    return widget.text.substring(
      starts[index],
      index + 1 < starts.length ? starts[index + 1] : widget.text.length,
    );
  }

  TextSpan _span(int index) {
    final text = _body(index);
    final hit = widget.highlight;
    if (hit == null) return TextSpan(text: text);
    final offset = widget.starts[index];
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

  Widget _page(int index) => ClipRect(
    key: ValueKey(index),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: double.infinity,
        child: SelectableText.rich(
          _span(index),
          style: widget.style,
          onTap: _tap,
          contextMenuBuilder: (_, editable) {
            final selected = editable.textEditingValue;
            final range = selected.selection;
            final word = range.isValid ? range.textInside(selected.text).trim() : '';
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editable.contextMenuAnchors,
              buttonItems: [
                ...editable.contextMenuButtonItems,
                if (word.isNotEmpty && word.length <= 128)
                  ContextMenuButtonItem(
                    label: '查词',
                    onPressed: () {
                      editable.hideToolbar();
                      widget.lookup(word);
                    },
                  ),
                if (word.isNotEmpty)
                  ContextMenuButtonItem(
                    label: '添加书签',
                    onPressed: () {
                      editable.hideToolbar();
                      widget.mark(widget.starts[index] + range.start, word);
                    },
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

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
        if (widget.mode == 3) {
          return CustomPaint(
            painter: _Turn(
              _body(from),
              _body(page),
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

class _Turn extends CustomPainter {
  _Turn(this.before, this.after, this.forward, this.fraction, this.style, this.paper, this.scale, this.direction);
  final String before, after;
  final bool forward;
  final double fraction;
  final TextStyle style;
  final Color paper;
  final TextScaler scale;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    void draw(String value) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textScaler: scale,
        textDirection: direction,
      )..layout(maxWidth: size.width);
      painter.paint(canvas, Offset.zero);
      painter.dispose();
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
