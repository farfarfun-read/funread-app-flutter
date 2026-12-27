import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'api.dart';

// These ordinals are shared with Rust's page_motion::touch.
enum _Event { down, move, timeout, up, cancel }
enum _Action { ignore, press, clear, hold, move, select, tap, menu, release, end }

class ReaderInput extends StatefulWidget {
  const ReaderInput({super.key, required this.channel, required this.config, required this.ratio,
    required this.onDrag, required this.hit, required this.selectionLayout});

  final MethodChannel channel;
  final Int32List? Function(Offset) hit;
  final Int32List Function(Int32List) selectionLayout;
  final ValueChanged<List?> onDrag;
  final List config;
  final double ratio;

  @override
  State<ReaderInput> createState() => _ReaderInputState();
}

class _ReaderInputState extends State<ReaderInput> {
  final _points = <int, Offset>{};
  Timer? _hold;
  VelocityTracker? _speed;
  _Action _state = _Action.ignore;
  bool _selected = false;
  bool _moved = false;
  Offset _down = Offset.zero;
  Offset _start = Offset.zero;
  double _y = 0;
  double _lastX = 0;
  double _x = 0;
  int _direction = 0;
  List? _drag;
  (Int32List, Int32List)? _selection;
  List<PointerEvent>? _waiting;

  bool get _scroll => widget.config[0] == 3;
  int get _threshold => widget.config[2];

  @override
  void didUpdateWidget(ReaderInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config[0] != widget.config[0] || oldWidget.ratio != widget.ratio) _reset();
  }

  void _reset() {
    _hold?.cancel();
    _points.clear();
    _selection = null;
    _waiting = null;
    _speed = null;
    _state = _Action.ignore;
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  void _send(String action, [Object? value]) {
    unawaited(widget.channel.invokeMethod<void>(action, value));
  }

  _Action _next(_Event event, Offset offset) {
    final next = _Action.values[readerTouch(_state.index, event.index, offset.dx, offset.dy,
      widget.config[1], _selected, _moved)];
    if (next != _Action.ignore) _state = next;
    return next;
  }

  Future<void> _longPress() async {
    if (_next(_Event.timeout, Offset.zero) != _Action.hold) return;
    // Selection depends on the exact glyph or image hit. Preserve events during the round trip.
    final pending = _waiting = <PointerEvent>[];
    try {
      final state = await widget.channel.invokeMethod<Int32List>('hold', widget.hit(_down));
      if (_waiting == pending) {
        _selected = state != null;
        if (state != null) _selection = (widget.selectionLayout(state), state);
      }
    } finally {
      if (_waiting == pending) {
        _waiting = null;
        for (final event in pending) {
          _pointer(event);
        }
      }
    }
  }

  void _pointer(PointerEvent event) {
    if (_waiting != null) {
      _waiting!.add(event);
      return;
    }
    final point = event.localPosition * widget.ratio;
    if (event is PointerDownEvent) {
      _points[event.pointer] = point;
      if (_points.length > 1) {
        if (_scroll) {
          _start = point;
          _y = point.dy;
        }
        return;
      }
      _selected = widget.config[3] == true;
      _moved = false;
      _drag = null;
      widget.onDrag(null);
      _direction = 0;
      _down = _start = point;
      _y = point.dy;
      _speed = _scroll ? VelocityTracker.withKind(event.kind) : null;
      if (_next(_Event.down, Offset.zero) == _Action.clear) _selected = false;
      _send('press', [point.dx, point.dy]);
      _hold = Timer(const Duration(milliseconds: 600), _longPress);
      return;
    }
    if (!_points.containsKey(event.pointer)) return;
    _points[event.pointer] = point;
    final primary = _points.values.first;
    if (event is PointerMoveEvent) {
      final action = _next(_Event.move, primary - _start);
      if (action == _Action.ignore) return;
      _hold?.cancel();
      if (action == _Action.select) {
        final selection = _selection;
        if (selection != null) {
          final (layout, anchor) = selection;
          final range = Int32List(7)..setRange(0, 6, anchor, 4);
          range[6] = 2;
          if (dragCursor(layout, range, primary.dx, primary.dy)) _send('cursorMove', range);
        }
      } else if (_scroll) {
        _scrollBy(event, primary);
      } else {
        _turn(primary);
      }
      return;
    }
    _points.remove(event.pointer);
    if (_points.isNotEmpty) {
      if (_scroll) {
        _start = primary;
        _y = primary.dy;
      }
      return;
    }
    _hold?.cancel();
    _selection = null;
    final cancel = event is PointerCancelEvent;
    final action = _next(cancel ? _Event.cancel : _Event.up, point - _start);
    switch (action) {
      case _Action.tap:
        _send('tap', widget.hit(_down));
      case _Action.menu:
        _send('selectionMenu');
      case _Action.release:
        final velocity = _speed?.getVelocity().pixelsPerSecond.dy ?? 0;
        _send('release', _scroll ? [_y.toInt(), velocity.toInt()] : _drag);
      default:
        break;
    }
    if (cancel) _send('cancelGesture');
  }

  void _scrollBy(PointerEvent event, Offset primary) {
    final point = _points.values.last;
    _speed?.addPosition(event.timeStamp, point);
    final delta = (point.dy - _y).toInt();
    final first = !_moved;
    if (first) {
      _moved = pageDrag(point.dx - _start.dx, point.dy - _start.dy, _threshold);
      if (_moved) _start = primary;
    }
    // A system scroll capture consumes the first delta as well.
    _send('dragScroll', [delta, first, _moved]);
    _y = first && _moved ? primary.dy : _y + delta;
  }

  void _turn(Offset primary) {
    final sum = _points.values.fold(Offset.zero, (a, b) => a + b);
    final drag = horizontalDrag(_start.dx, _start.dy, sum.dx, sum.dy,
      _points.length, _threshold, _direction, _moved ? _lastX : primary.dx);
    if (drag == 0) return;
    if (!_moved) {
      _direction = drag < 0 ? 1 : 2;
      _moved = true;
      _start = primary;
      _x = primary.dx;
    }
    _lastX = _x;
    _x = sum.dx;
    final first = _drag == null;
    _drag = [drag, _start.dx, _start.dy, sum.dx, sum.dy];
    if (first) _send('preview', _drag);
    widget.onDrag(_drag);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _pointer, onPointerMove: _pointer,
    onPointerUp: _pointer, onPointerCancel: _pointer,
  );
}
