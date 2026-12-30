import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'reader_theme.dart';

Future<Uint8List> renderSvg(Uint8List bytes) async {
  final data = await compute(svgPixels, bytes);
  return rgbaPng(base64Decode(data[2]), data[0], data[1]);
}

Future<Uint8List> rgbaPng(Uint8List pixels, int width, int height) async {
  final image = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, image.complete);
  final result = await image.future;
  try {
    final png = await result.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw const FormatException('无法转换图片');
    return Uint8List.sublistView(png);
  } finally {
    result.dispose();
  }
}

Future<void> showPhoto(BuildContext context, {required Future<Uint8List> Function() load, required String label}) {
  final color = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config['background'];
  final background = color == null ? Theme.of(context).colorScheme.surface : Color(color);
  return showDialog<void>(
    context: context,
    builder: (_) => Material(
      color: background,
      child: SizedBox.expand(child: PhotoPanel(load: load, label: label)),
    ),
  );
}

Future<void> showPhotos(
  BuildContext context, {
  required int count,
  required Future<Uint8List> Function(int) load,
  int initial = 0,
}) async {
  if (count == 0) return;
  var index = initial.clamp(0, count - 1);
  var key = GlobalKey<PhotoState>();
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, update) {
          void move(int offset) => update(() {
            index += offset;
            key = GlobalKey<PhotoState>();
          });
          final current = index;
          final label = '${current + 1} / $count';
          return Scaffold(
            appBar: AppBar(
              title: Text(label),
              actions: [
                IconButton(
                  tooltip: '上一张',
                  onPressed: index > 0 ? () => move(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: '下一张',
                  onPressed: index < count - 1 ? () => move(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(
                  tooltip: '向右旋转',
                  onPressed: () => key.currentState?.rotate(90),
                  icon: const Icon(Icons.rotate_right),
                ),
              ],
            ),
            body: SafeArea(
              child: PhotoPanel(key: key, load: () => load(current), label: label),
            ),
          );
        },
      ),
    ),
  );
}

Future<Uint8List> epubCover(Library db, String url) async {
  final bytes = await db.epubImage(url, 'cover.jpeg');
  if (bytes.length >= 2 &&
      (bytes[0] == 0x1f && bytes[1] == 0x8b ||
          utf8.decode(bytes.take(1024).toList(), allowMalformed: true).trimLeft().startsWith('<'))) {
    return renderSvg(bytes);
  }
  return bytes;
}

class PhotoPanel extends StatefulWidget {
  const PhotoPanel({super.key, required this.load, this.decode = renderSvg, this.label = '预览',
      this.fill = false, this.previewOnTap = false, this.antiAlias = false, this.onSize, this.onHold});
  final Future<Uint8List> Function() load;
  final Future<Uint8List> Function(Uint8List) decode;
  final String label;
  final bool fill, previewOnTap, antiAlias;
  final ValueChanged<Size>? onSize;
  final void Function(Offset, PhotoState)? onHold;

  @override
  State<PhotoPanel> createState() => PhotoState();
}

class PhotoState extends State<PhotoPanel> with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 340);
  late final _motion = AnimationController(vsync: this, duration: _duration);
  late var _image = _load(widget.load);
  final _touches = <int, Offset>{};
  VelocityTracker? _velocity;
  VoidCallback? _step;
  Offset? _down;
  Offset _tap = Offset.zero;
  double? _span;
  Duration? _firstPinch;
  double _scale = 1;
  double _degrees = 0;
  double _ratio = 1;
  Size _view = Size.zero;
  Size _pixels = Size.zero;
  Offset _center = Offset.zero;

  Future<Size> _size(MemoryImage image) async {
    final stream = image.resolve(ImageConfiguration.empty);
    final size = Completer<Size>();
    final listener = ImageStreamListener(
      (info, _) {
        if (!size.isCompleted) size.complete(Size(info.image.width.toDouble(), info.image.height.toDouble()));
        info.dispose();
      },
      onError: (error, trace) {
        if (!size.isCompleted) size.completeError(error, trace);
      },
    );
    stream.addListener(listener);
    try {
      return await size.future;
    } finally {
      stream.removeListener(listener);
    }
  }

  Future<Uint8List> get bytes async => (await _image).image.bytes;

  Future<void> preview() => showPhoto(context, load: () => bytes, label: '插图预览');

  Future<void> refresh(Future<Uint8List> Function() load) async {
    final image = await _load(load);
    if (!mounted) return;
    setState(() {
      _image = Future.value(image);
    });
  }

  Future<({MemoryImage image, String label})> _load(Future<Uint8List> Function() load) async {
    final bytes = await load();
    var image = MemoryImage(bytes);
    try {
      _pixels = await _size(image);
    } catch (_) {
      if (!mounted) rethrow;
      image = MemoryImage(await widget.decode(bytes));
      _pixels = await _size(image);
    }
    if (mounted) widget.onSize?.call(_pixels);
    return (image: image, label: widget.label);
  }

  @override
  void initState() {
    super.initState();
    _motion.addListener(() => setState(() => _step?.call()));
  }

  void rotate(double degrees) => setState(() => _degrees += degrees);

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  double get _fit {
    final scale = math.min(_view.width / _pixels.width, _view.height / _pixels.height);
    return widget.fill ? scale : math.min(1.0, scale);
  }

  Rect _bounds(Offset center, double scale, double degrees) {
    final radians = degrees * math.pi / 180;
    final x = math.cos(radians).abs(), y = math.sin(radians).abs();
    final size = _pixels * (_fit * scale);
    return Rect.fromCenter(
      center: center,
      width: size.width * x + size.height * y,
      height: size.height * x + size.width * y,
    );
  }

  void _animate(Offset center, double scale, double degrees, {bool zoomAtTap = false}) {
    final start = _center, zoom = _scale, angle = _degrees;
    final rect = _bounds(center, scale, degrees);
    double settle(double point, double start, double end, double extent, double source) {
      if (end - start <= extent) return extent / 2;
      if (zoomAtTap || degrees != 0) return point - photoOffset(start, end, extent);
      return photoLeft(point, source, extent, _fit, scale) + (end - start) / 2;
    }

    final end = Offset(
      settle(center.dx, rect.left, rect.right, _view.width, _pixels.width),
      settle(center.dy, rect.top, rect.bottom, _view.height, _pixels.height),
    );
    _step = () {
      final t = Curves.decelerate.transform(_motion.value);
      _center = Offset.lerp(start, end, t)!;
      _scale = zoom + (scale - zoom) * t;
      _degrees = angle + (degrees - angle) * t;
    };
    _motion.forward(from: 0);
  }

  void _zoom() {
    final next = _scale > 1 ? 1.0 : 2.5;
    final focus = next == 1 ? _view.center(Offset.zero) : _tap;
    _animate(focus + (_center - focus) * (next / _scale), next, _degrees, zoomAtTap: true);
  }

  void _start(PointerDownEvent event) {
    _motion.stop();
    final point = event.localPosition * _ratio;
    _touches[event.pointer] = point;
    _span = null;
    _firstPinch = null;
    if (_touches.length == 1) {
      _down = point;
      _velocity = VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, event.localPosition);
    } else {
      _velocity = null;
      _down = null;
    }
  }

  void _move(PointerMoveEvent event) {
    final old = _touches[event.pointer];
    if (old == null) return;
    final point = event.localPosition * _ratio;
    _touches[event.pointer] = point;
    if (_touches.length > 1) {
      final a = _touches.values.first, b = _touches.values.last;
      final span = (a - b).distance;
      final previous = _span;
      _span = span;
      // Android delivers a separate move for each pointer in the same sample.
      _firstPinch ??= event.timeStamp;
      if (previous == null || event.timeStamp == _firstPinch || previous <= 0 || span <= 0) return;
      final focus = (a + b) / 2;
      final zoom = (_scale * span / previous).clamp(0.01, 20.0);
      setState(() {
        _center = focus + (_center - focus + (point - old) / 2) * (zoom / _scale);
        _scale = zoom;
      });
      return;
    }
    _velocity?.addPosition(event.timeStamp, event.localPosition);
    final delta = point - (_down ?? old);
    if (_down != null && delta.distance < kTouchSlop * _ratio) return;
    _down = null;
    final r = _bounds(_center, _scale, _degrees);
    final limit = (140 * _ratio).toInt();
    setState(
      () => _center += Offset(
        photoDrag(r.left, r.right, _view.width, delta.dx, limit),
        photoDrag(r.top, r.bottom, _view.height, delta.dy, limit),
      ),
    );
  }

  void _end(PointerEvent event) {
    _touches.remove(event.pointer);
    _span = null;
    _firstPinch = null;
    if (_touches.isNotEmpty || _motion.isAnimating) return;
    if (_down != null && _degrees % 90 == 0 && _scale >= 1 && _scale <= 2.5) return;
    final speed = _velocity?.getVelocity().pixelsPerSecond ?? Offset.zero;
    final r = _bounds(_center, _scale, _degrees);
    double travel(double v, double start, double end, double extent) {
      if (_down != null ||
          event is PointerCancelEvent ||
          v.abs() < kMinFlingVelocity ||
          start >= 0 ||
          end <= extent) {
        return 0;
      }
      final fling = ClampingScrollSimulation(
        position: 0,
        velocity: v.clamp(-kMaxFlingVelocity, kMaxFlingVelocity),
      );
      return (fling.x(_duration.inMilliseconds / 1000) * _ratio).clamp(extent - end, -start);
    }

    final offset = Offset(
      travel(speed.dx, r.left, r.right, _view.width),
      travel(speed.dy, r.top, r.bottom, _view.height),
    );
    _animate(_center + offset, _scale.clamp(1.0, 2.5), photoRotation(_degrees));
  }

  @override
  Widget build(BuildContext context) {
    final hold = widget.onHold;
    final panel = _panel();
    return hold == null ? panel : GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (event) => hold(event.globalPosition, this),
      child: panel,
    );
  }

  Widget _panel() => FutureBuilder(
    future: _image,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Icon(Icons.broken_image_outlined));
      final data = snapshot.data;
      if (data == null) return const SizedBox.shrink();
      final ratio = MediaQuery.devicePixelRatioOf(context);
      return LayoutBuilder(
        builder: (context, constraints) {
          final view = constraints.biggest * ratio;
          if (view != _view || ratio != _ratio) {
            _motion.stop();
            _view = view;
            _ratio = ratio;
            _center = view.center(Offset.zero);
            _scale = 1;
            _degrees = 0;
          }
          final transform = Matrix4.identity()
            ..translateByDouble(_center.dx / ratio, _center.dy / ratio, 0, 1)
            ..rotateZ(_degrees * math.pi / 180)
            ..scaleByDouble(_scale * _fit, _scale * _fit, 1, 1)
            ..translateByDouble(-_pixels.width / ratio / 2, -_pixels.height / ratio / 2, 0, 1);
          final image = Image(
            image: data.image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.low,
            isAntiAlias: widget.antiAlias,
            excludeFromSemantics: true,
            frameBuilder: (_, child, frame, _) =>
                frame == null ? const SizedBox.shrink() : Semantics(image: true, label: data.label, child: child),
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.previewOnTap ? preview : null,
            onDoubleTapDown: (event) => _tap = event.localPosition * ratio,
            onDoubleTap: _zoom,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _start,
              onPointerMove: _move,
              onPointerUp: _end,
              onPointerCancel: _end,
              child: ClipRect(
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      width: _pixels.width / ratio,
                      height: _pixels.height / ratio,
                      child: Transform(transform: transform, child: image),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
