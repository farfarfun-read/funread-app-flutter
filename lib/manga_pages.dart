import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'manga_settings.dart';
import 'api.dart';

typedef MangaImage = Future<Uint8List?> Function(int id, int token);

// Only one speculative request runs at a time. A visible page may take it over.
class MangaPreloader {
  MangaPreloader(this.load, this.cancel, this.maxBytes);

  final MangaImage load;
  final ValueChanged<int> cancel;
  final int maxBytes;
  final _ready = <int, Uint8List>{};
  final _shown = <int>{};
  Set<int> _queue = {};
  int _bytes = 0;
  int? _id;
  Future<Uint8List?>? _pending;

  void plan(Iterable<int> pages) {
    final ids = pages.toSet();
    _shown.retainAll(ids);
    _ready.removeWhere((id, bytes) {
      if (ids.contains(id)) return false;
      _bytes -= bytes.length;
      return true;
    });
    final id = _id;
    if (id != null && !ids.contains(id)) {
      _pending = null;
      _id = null;
      cancel(-id);
    }
    _queue = ids..removeAll(_shown)..removeAll(_ready.keys);
    _queue.remove(_id);
    _next();
  }

  Future<Uint8List?>? take(int id, ValueChanged<int> adopt) {
    _shown.add(id);
    _queue.remove(id);
    final data = _ready.remove(id);
    if (data != null) {
      _bytes -= data.length;
      _next();
      return Future.value(data);
    }
    if (_id != id) return null;
    final result = _pending;
    _pending = null;
    _id = null;
    adopt(-id);
    _next();
    return result;
  }

  Future<void> _next() async {
    if (_pending != null || _queue.isEmpty || _bytes >= maxBytes) return;
    final id = _id = _queue.first;
    _queue.remove(id);
    final request = _pending = load(id, -id);
    try {
      final data = await request;
      if (_pending != request || data == null) return;
      if (data.length > maxBytes - _bytes) {
        _queue.clear();
      } else {
        _ready[id] = data;
        _bytes += data.length;
      }
    } catch (_) {
      // The foreground request retains the normal retry and error UI.
    } finally {
      if (_pending == request) {
        _pending = null;
        _id = null;
        _next();
      }
    }
  }
}

// Only the visible slivers need rows, even when a chapter has thousands of images.
class MangaRows {
  MangaRows(this.chapters);

  final List chapters;

  static int _size(Map chapter) => (chapter['count'] as int) + switch (chapter['kind']) {
    0 => 0,
    1 => 2,
    2 => 1,
    _ => throw FormatException('Unknown manga chapter kind'),
  };

  int get length => chapters.fold<int>(0, (total, chapter) => total + _size(chapter));

  int indexOf(int id) {
    var start = 0;
    for (final chapter in chapters) {
      final size = _size(chapter);
      final offset = id - (chapter['first'] as int);
      if (offset >= 0 && offset < size) return start + offset;
      start += size;
    }
    return -1;
  }

  Map operator [](int index) {
    var offset = index;
    for (final chapter in chapters) {
      final size = _size(chapter);
      if (offset >= size) {
        offset -= size;
        continue;
      }
      if (offset < 0) break;
      final id = (chapter['first'] as int) + offset;
      final kind = chapter['kind'];
      final title = chapter['title'];
      if (kind == 2) return {'id': id, 'message': title, 'volume': true};
      if (kind == 1 && (offset == 0 || offset == size - 1)) {
        return {'id': id, 'message': offset == 0 ? '阅读 $title' : '已读完 $title', 'volume': false};
      }
      return {'id': id, 'last': offset == size - (kind == 1 ? 2 : 1)};
    }
    throw RangeError.index(index, this);
  }
}

class MangaPages extends StatefulWidget {
  const MangaPages({super.key, required this.rows, required this.state, required this.load,
    required this.cancel, required this.onCenter, required this.onMenu, required this.onMore, this.onRetry, this.onImage});

  final MangaImage load;
  final ValueChanged<int> cancel;
  final void Function(int id, int jump) onCenter;
  final ValueChanged<int>? onRetry, onImage;
  final VoidCallback onMenu, onMore;

  final MangaRows rows;
  final Map state;

  @override
  State<MangaPages> createState() => MangaPagesState();
}

class MangaPagesState extends State<MangaPages> with SingleTickerProviderStateMixin {
  final _keys = <int, GlobalKey>{};
  final _downloads = <int, ValueChanged<int>>{};
  final _touches = <int, Offset>{};
  late final Ticker _ticker = createTicker(_advance);
  Timer? _timer;
  Duration? _lastTick;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _center = UniqueKey();
  late int _anchor;
  late List<double> _matrix;
  late List<List<double>> _tones;
  int? _reported;
  int _layout = 0;
  int _token = 0;
  double _scale = 1;
  Offset _pan = Offset.zero;
  Offset _doubleTap = Offset.zero;
  bool _scheduled = false;

  bool get _horizontal => widget.state['horizontal'] == true;
  bool get _zoom => widget.state['disableScale'] != true;

  @override
  void initState() {
    super.initState();
    _anchor = widget.state['current'];
    _tones = mangaTones(widget.state['filter']);
    _matrix = mangaMatrix(mangaColors(widget.state['color']).sublist(1));
    _motion();
  }

  @override
  void didUpdateWidget(MangaPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state['color'] != widget.state['color']) {
      _matrix = mangaMatrix(mangaColors(widget.state['color']).sublist(1));
    }
    if (oldWidget.state['filter'] != widget.state['filter']) {
      _tones = mangaTones(widget.state['filter']);
    }
    if (oldWidget.state['jump'] != widget.state['jump'] ||
        (oldWidget.rows != widget.rows && widget.rows.indexOf(_anchor) < 0)) {
      _anchor = widget.state['current'];
      _layout++;
      _keys.clear();
      _reported = null;
    }
    if (!_zoom || oldWidget.state['horizontal'] != widget.state['horizontal']) {
      _scale = 1;
      _pan = Offset.zero;
    }
    if (oldWidget.state['mode'] != widget.state['mode'] || oldWidget.state['millis'] != widget.state['millis']) {
      _motion();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void progress(int token, int percent) => _downloads[token]?.call(percent);

  void _motion() {
    _timer?.cancel();
    _ticker.stop();
    _lastTick = null;
    final millis = widget.state['millis'] as int;
    if (millis <= 0) return;
    if (widget.state['mode'] == 1) {
      _timer = Timer.periodic(Duration(milliseconds: millis), (_) => scroll(1));
    } else if (widget.state['mode'] == 2) {
      _ticker.start();
    }
  }

  void _advance(Duration elapsed) {
    final last = _lastTick;
    _lastTick = elapsed;
    if (last == null || !_scroll.hasClients || _touches.isNotEmpty) return;
    final position = _scroll.position;
    final delta = (elapsed - last).inMicroseconds * 10 / widget.state['millis'] /
        MediaQuery.devicePixelRatioOf(context);
    if (position.extentAfter > 0) {
      _scroll.jumpTo((position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent).toDouble());
    }
  }

  void scroll(int direction) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final target = (p.pixels + p.viewportDimension * direction).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
    if (widget.state['instant'] == true) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  // Measure the center after image decoding, not just after scroll events.
  void _reportCenter() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final viewport = context.findRenderObject() as RenderBox;
      final point = viewport.localToGlobal(viewport.size.center(Offset.zero));
      _keys.removeWhere((_, key) => key.currentContext == null);
      for (final entry in _keys.entries) {
        final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize) continue;
        if (!(Offset.zero & box.size).contains(box.globalToLocal(point))) continue;
        if (_reported != entry.key) {
          _reported = entry.key;
          widget.onCenter(entry.key, widget.state['jump']);
        }
        break;
      }
    });
  }

  void _move(PointerMoveEvent event, Size size) {
    final previous = _touches[event.pointer];
    _touches[event.pointer] = event.localPosition;
    if (!_zoom || previous == null) return;
    if (_touches.length == 2) {
      final other = _touches.entries.firstWhere((e) => e.key != event.pointer).value;
      final distance = (previous - other).distance;
      if (distance == 0) return;
      _scale = (_scale * (event.localPosition - other).distance / distance).clamp(.5, 3).toDouble();
    } else if (_scale > 1) {
      final edge = _scroll.hasClients && _scroll.position.atEdge;
      _pan += Offset(!_horizontal || edge ? event.delta.dx : 0, _horizontal || edge ? event.delta.dy : 0);
    } else {
      return;
    }
    final density = MediaQuery.devicePixelRatioOf(context);
    double bound(double length, double offset) {
      final half = (length * density).round() ~/ 2;
      return mangaPan(_scale, half, half, offset * density) / density;
    }
    setState(() => _pan = Offset(bound(size.width, _pan.dx), bound(size.height, _pan.dy)));
  }

  void _end(PointerEvent event) {
    _touches.remove(event.pointer);
    if (_touches.length == 1) setState(() {});
  }

  Widget _row(Map row, Size size) {
    final id = row['id'] as int;
    final horizontal = _horizontal;
    return SizeChangedLayoutNotifier(
      key: _keys.putIfAbsent(id, () => GlobalKey()),
      child: row.containsKey('message')
          ? SizedBox(width: size.width, height: row['volume'] ? size.height : 96,
              child: Center(child: Text(row['message'], style: const TextStyle(
                fontSize: 14, color: Colors.white, fontWeight: FontWeight.bold))))
          : GestureDetector(
              onLongPress: widget.onImage == null ? null : () => widget.onImage!(id),
              child: _PageImage(
                key: ValueKey(id), tones: _tones,
                id: id, size: size, horizontal: horizontal, last: row['last'],
                downloads: _downloads, nextToken: () => ++_token, load: widget.load, cancel: widget.cancel,
                onRetry: widget.onRetry,
                matrix: _matrix,
              ),
            ),
    );
  }

  Widget _tail(Size size) {
    final status = widget.state['tail'];
    return SizedBox(width: size.width, height: 48, child: Center(child: switch (status) {
      'end' => const Text('暂无章节了！', style: TextStyle(color: Colors.white)),
      'retry' => TextButton(onPressed: widget.onMore,
        child: const Text('加载失败，点击重试', style: TextStyle(color: Colors.white))),
      'loading' => const CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      _ => const SizedBox.shrink(),
    }));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final size = constraints.biggest;
    final rows = widget.rows;
    final start = rows.indexOf(_anchor);
    if (start < 0) return const SizedBox.shrink();
    _reportCenter();
    final height = _scale < 1 ? size.height / _scale : size.height;
    final viewport = Size(size.width, height);
    final list = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) { _reportCenter(); return false; },
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) { _reportCenter(); return false; },
        child: CustomScrollView(
          key: ValueKey(_layout),
          controller: _scroll,
          center: _center,
          scrollDirection: _horizontal ? Axis.horizontal : Axis.vertical,
          physics: _touches.length > 1 ? const NeverScrollableScrollPhysics()
              : widget.state['snap'] == true ? const PageScrollPhysics() : const ClampingScrollPhysics(),
          slivers: [
            SliverList.builder(itemCount: start,
              itemBuilder: (_, i) => _row(rows[start - 1 - i], viewport)),
            SliverList.builder(key: _center, itemCount: rows.length - start,
              itemBuilder: (_, i) => _row(rows[start + i], viewport)),
            SliverToBoxAdapter(child: _tail(viewport)),
          ],
        ),
      ),
    );
    return Listener(
      onPointerDown: (event) {
        _touches[event.pointer] = event.localPosition;
        if (_touches.length == 2) setState(() {});
      },
      onPointerMove: (event) => _move(event, size),
      onPointerCancel: _end,
      onPointerUp: _end,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (tap) {
          if (widget.state['menu'] == true || widget.state['loading'] == true) return;
          final point = tap.localPosition;
          switch (mangaTap(point.dx, point.dy, size.width, size.height,
              MediaQuery.devicePixelRatioOf(context), widget.state['disableClick'])) {
            case 0:
              widget.onMenu();
            case 1:
              scroll(-1);
            case 2:
              scroll(1);
          }
        },
        onDoubleTapDown: _zoom ? (event) => _doubleTap = event.localPosition : null,
        onDoubleTap: _zoom ? () => setState(() {
          _scale = _scale == 1 ? 2 : 1;
          _pan = _scale == 1 ? Offset.zero : size.center(Offset.zero) - _doubleTap;
        }) : null,
        child: ClipRect(child: OverflowBox(minHeight: height, maxHeight: height,
          child: Transform.translate(offset: _pan, child: Transform.scale(scale: _scale, child: list)))),
      ),
    );
  });
}

class _PageImage extends StatefulWidget {
  const _PageImage({super.key, required this.id, required this.size, required this.horizontal,
    required this.last, required this.tones, required this.matrix, required this.downloads, required this.nextToken,
    required this.load, required this.cancel, this.onRetry});

  final MangaImage load;
  final ValueChanged<int> cancel;

  final ValueChanged<int>? onRetry;
  final int id;
  final Size size;
  final bool horizontal, last;
  final List<List<double>> tones;
  final List<double> matrix;
  final Map<int, ValueChanged<int>> downloads;
  final int Function() nextToken;

  @override
  State<_PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<_PageImage> {
  late int _token;
  int _percent = 0;
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _token = widget.nextToken();
    widget.downloads[_token] = (value) {
      if (mounted && _percent != value) setState(() => _percent = value);
    };
    try {
      final bytes = await widget.load(widget.id, _token);
      if (mounted) setState(() { _bytes = bytes; _failed = bytes == null; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) widget.downloads.remove(_token);
    }
  }

  @override
  void dispose() {
    if (widget.downloads.remove(_token) != null) widget.cancel(_token);
    super.dispose();
  }

  Widget _placeholder(bool failed) => SizedBox.fromSize(size: widget.size, child: Center(
    child: failed ? TextButton(onPressed: () {
      widget.onRetry?.call(widget.id);
      setState(() { _bytes = null; _failed = false; _percent = 0; });
      _load();
    }, child: const Text('重新加载', style: TextStyle(color: Colors.white, fontSize: 18)))
    : Stack(alignment: Alignment.center, children: [
      const CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
      Text('$_percent%', style: const TextStyle(color: Colors.white, fontSize: 14)),
    ]),
  ));

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return _placeholder(_failed);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.last && !widget.horizontal ? widget.size.height * 2 / 3 : 0),
      child: Align(alignment: Alignment.topCenter, heightFactor: 1, widthFactor: 1,
        child: Image.memory(bytes, width: widget.size.width,
          height: widget.horizontal ? widget.size.height : null,
          fit: widget.horizontal ? BoxFit.contain : BoxFit.fitWidth,
          errorBuilder: (_, _, _) => _placeholder(true),
          frameBuilder: (_, child, frame, _) {
            if (frame == null) return _placeholder(false);
            for (final matrix in widget.tones) {
              child = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
            }
            return ColorFiltered(colorFilter: ColorFilter.matrix(widget.matrix), child: child);
          },
        ),
      ),
    );
  }
}
