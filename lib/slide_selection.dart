import 'dart:math' show max, min;

import 'package:flutter/gestures.dart' show DragStartBehavior, HitTestResult;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;

/// Reorderable management rows with the Android checkbox strip (16–50 dp).
class SlideSelectionList extends StatefulWidget {
  const SlideSelectionList({
    super.key, required this.rows, required this.isSelected, required this.onToggle,
    required this.itemBuilder, required this.onReorderItem, this.onReorderStart, this.enabled = true,
  });

  final List<Map> rows;
  final bool Function(Map row) isSelected;
  final ValueChanged<List<Map>> onToggle;
  final IndexedWidgetBuilder itemBuilder;
  final ReorderCallback onReorderItem;
  final ValueChanged<int>? onReorderStart;
  final bool enabled;

  @override
  State<SlideSelectionList> createState() => _SlideSelectionState();
}

class _SlideSelectionState extends State<SlideSelectionList> {
  final _scroll = ScrollController();
  EdgeDraggingAutoScroller? _autoScroll;
  Offset? _pointer;
  double _down = 0;
  int? _anchor;
  int _end = 0;
  bool _checking = false;

  @override
  void didUpdateWidget(SlideSelectionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || oldWidget.rows != widget.rows) _stop();
  }

  @override
  void dispose() {
    _stop();
    _scroll.dispose();
    super.dispose();
  }

  void _stop() {
    _autoScroll?.stopAutoScroll();
    _autoScroll = null;
    _pointer = null;
    _anchor = null;
  }

  // ToggleAndReverse uses the first row's state for the entire gesture.
  void _extend(int index) {
    final first = _anchor == null;
    if (first) {
      _anchor = _end = index;
      _checking = !widget.isSelected(widget.rows[index]);
    } else if (_end == index) {
      return;
    }
    final low = min(_anchor!, index), high = max(_anchor!, index);
    final changes = <Map>[];
    for (var i = min(_end, index); i <= max(_end, index); i++) {
      final row = widget.rows[i];
      final checked = (i >= low && i <= high) == _checking;
      if (widget.isSelected(row) != checked) changes.add(row);
    }
    _end = index;
    if (changes.isNotEmpty) widget.onToggle(changes);
  }

  void _slide() {
    if (!mounted || _pointer == null || !_scroll.hasClients || !widget.enabled) return;
    final scrollable = _scroll.position.context as ScrollableState;
    final box = scrollable.context.findRenderObject() as RenderBox;
    final height = box.size.height;
    if (height < 4) return;
    final y = box.globalToLocal(_pointer!).dy.clamp(1.0, height - 1);
    final point = Offset(box.size.width / 2, y);
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, box.localToGlobal(point), View.of(context).viewId);
    for (final hit in hits.path) {
      if (hit.target case RenderMetaData(metaData: (_SlideSelectionState page, int index)) when page == this) {
        _extend(index);
        break;
      }
    }
    if (_anchor == null) return;
    // The first and last fifth of the viewport scroll as the finger moves
    // toward that edge. EdgeDraggingAutoScroller accepts a local rectangle.
    final edge = height / 5;
    final towardEdge = y < edge && _pointer!.dy < _down || y > height - edge && _pointer!.dy > _down;
    _autoScroll ??= EdgeDraggingAutoScroller(scrollable, velocityScalar: 25, onScrollViewScrolled: _slide);
    _autoScroll!.startAutoScrollIfNecessary(Rect.fromCenter(center: point, width: 1,
        height: towardEdge ? edge * 2 : 1));
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    ReorderableListView.builder(
      scrollController: _scroll, buildDefaultDragHandles: false, itemCount: widget.rows.length,
      itemBuilder: (context, index) {
        final child = widget.itemBuilder(context, index);
        return MetaData(key: ValueKey(child.key!), metaData: (this, index), child: child);
      },
      onReorderStart: (index) {
        _stop();
        widget.onReorderStart?.call(index);
      },
      onReorderItem: widget.onReorderItem,
    ),
    if (widget.enabled) PositionedDirectional(start: 16, width: 34, top: 0, bottom: 0,
      child: GestureDetector(
        excludeFromSemantics: true, behavior: HitTestBehavior.translucent, dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (event) {
          _down = event.globalPosition.dy;
          _pointer = event.globalPosition;
          _slide();
        },
        onVerticalDragUpdate: (event) {
          if (_pointer == null) return;
          _pointer = event.globalPosition;
          _slide();
        },
        onVerticalDragEnd: (_) => _stop(), onVerticalDragCancel: _stop,
      )),
  ]);
}
