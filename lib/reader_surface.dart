import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_curl.dart';
import 'reader_menu.dart';
import 'reader_search.dart';
import 'reader_pages.dart';
import 'reader_input.dart';
import 'reader_decor.dart';

class ReaderSurface extends StatefulWidget {
  const ReaderSurface({super.key});

  @override
  State<ReaderSurface> createState() => _ReaderSurfaceState();
}

class _ReaderSurfaceState extends State<ReaderSurface> with TickerProviderStateMixin {
  static const _channel = MethodChannel('funread/readerSurface');
  final _pages = ReaderPages();
  Map? _frame;
  int _font = 0;
  String? _family;
  final _images = <int, ui.Image?>{};
  int _imageRevision = 0;
  bool _painted = false;
  bool _loadingNumbers = false;
  int? _navigation;
  bool _menu = false;
  bool _search = false;
  bool _showingNotice = false;

  late final _release = AnimationController(vsync: this);
  int? _turnId;

  late final _scroll = createTicker(_scrollTick);
  late final _automatic = createTicker(_autoTick);
  final _progress = Float64List(3);
  final _reveal = ValueNotifier(0);
  int _lastTick = 0;
  int _lastOffset = 0;
  Timer? _ink;
  List? _manual;
  List? _paging;

  void _syncMotion(Map data) {
    final manual = data['scroll'] as List?;
    if (!listEquals(manual, _manual)) {
      _scroll.stop();
      _lastOffset = 0;
      _manual = manual;
      if (manual != null) _scroll.start();
    }

    final paging = data['automatic'] as List?;
    if (listEquals(paging, _paging)) return;
    if (_paging?[1] != paging?[1]) {
      _progress.fillRange(0, 3, 0);
      _reveal.value = 0;
    }
    _paging = paging;
    _ink?.cancel();
    _automatic.stop();
    _lastTick = 0;
    if (paging == null) return;
    // AutoPageState is shared with the Rust state machine.
    if (paging[2] == 1) {
      _automatic.start();
    } else if (paging[2] == 3) {
      _ink = Timer(Duration(seconds: paging[4]), () {
        _channel.invokeMethod<void>('automatic', [paging.first, 0]);
      });
    }
  }

  void _autoTick(Duration elapsed) {
    final paging = _paging!;
    final delta = elapsed.inMilliseconds - _lastTick;
    _lastTick = elapsed.inMilliseconds;
    final scroll = paging[5] == true;
    final done = autoPageStep(_progress, paging[3], paging[4], delta, scroll);
    if (done) _automatic.stop();
    if (!scroll) _reveal.value = _progress[2].toInt();
    if (done || (scroll && _progress[1] > 0)) {
      _channel.invokeMethod<void>('automatic', [paging.first, scroll ? _progress[1].toInt() : 0]);
    }
    _progress[1] = 0;
  }

  void _scrollTick(Duration elapsed) {
    final manual = _manual!;
    final duration = manual[1] as int;
    final distance = manual[2] as int;
    final t = duration <= 0 ? 1.0 : (elapsed.inMilliseconds / duration).clamp(0.0, 1.0);
    final fling = manual[3] == true;
    final offset = fling ? flingPixels(t, distance)
        : (const Cubic(.22, 1, .36, 1).transform(t) * distance + .5).floor();
    final done = t >= 1 || (fling && offset == distance);
    if (done) _scroll.stop();
    if (done || offset != _lastOffset) {
      _lastOffset = offset;
      _channel.invokeMethod<void>('scroll', [manual.first, offset, done]);
    }
  }

  Map? _request;
  List? _movement;

  Map _turn(Map? request) {
    _request = request;
    final frame = turnFrame(request ?? const {}, request?['speed'] == 0 ? _movement : null);
    _syncRelease(frame);
    return frame;
  }

  void _move(List? movement) {
    _movement = movement;
    final request = _request;
    if (movement == null || request == null || request['speed'] != 0) return;
    setState(() => _frame = {..._frame!, 'turn': turnFrame(request, movement)});
  }

  void _syncRelease(Map? turn) {
    final release = turn?['release'] as List?;
    final id = release?.first as int?;
    if (id == _turnId) return;
    _turnId = id;
    _release.stop();
    if (release == null) return;
    _release.duration = Duration(milliseconds: release[1]);
    unawaited(_release.forward(from: 0).then((_) {
      if (mounted && _turnId == id) {
        unawaited(_channel.invokeMethod<void>('settled', id));
      }
    }));
  }

  Future<void> _loadNumbers() async {
    _loadingNumbers = true;
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('numbers');
      if (bytes == null || !mounted) return;
      final loader = FontLoader('ReaderNumbers')..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      if (mounted) setState(() => _imageRevision++);
    } on PlatformException catch (error) {
      debugPrint('Reader number font unavailable ${error.code}');
    }
  }

  Future<void> _decode(int id) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('image', id);
      if (bytes == null || !mounted || !_images.containsKey(id)) return;
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        if (!mounted || !_images.containsKey(id)) {
          frame.image.dispose();
          return;
        }
        setState(() {
          _images[id] = frame.image;
          _imageRevision++;
        });
      } finally {
        codec.dispose();
      }
    } on Exception catch (error) {
      debugPrint('Reader image unavailable ${error.runtimeType}');
    }
  }

  void _syncImages(List images, [int background = 0]) {
    final visible = {for (final image in images) image['id'] as int};
    if (background != 0) visible.add(background);
    _images.removeWhere((id, image) {
      if (visible.contains(id)) return false;
      image?.dispose();
      return true;
    });
    for (final id in visible) {
      if (_images.containsKey(id)) continue;
      _images[id] = null;
      unawaited(_decode(id));
    }
  }

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (kDebugMode && call.method == 'motion') {
        return [_paging?.first, _ink?.isActive == true, _automatic.isActive];
      }
      if (kDebugMode && call.method == 'selectionHits') {
        return [
          for (final point in call.arguments as List)
            for (final drag in [false, true])
              _pages.hit(_frame!, point[0], point[1], drag: drag),
        ];
      }
      if (kDebugMode && call.method == 'curlFrames') {
        return [for (final sample in call.arguments as List) curlGeometry(sample)];
      }
      if (call.method == 'navigation') {
        setState(() => _navigation = call.arguments as int?);
        return null;
      }
      if (call.method == 'controls') {
        final flags = call.arguments as List;
        setState(() {
          _menu = flags[0] == true;
          _search = flags[1] == true;
        });
        return null;
      }
      if (call.method == 'dismissPicker') {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
        return null;
      }
      if (call.method == 'notice') {
        final message = call.arguments as String?;
        final messenger = ScaffoldMessenger.of(context);
        if (message == null) {
          messenger.hideCurrentSnackBar();
        } else if (!_showingNotice) {
          _showingNotice = true;
          final notice = messenger.showSnackBar(SnackBar(
            content: Text(message), duration: const Duration(milliseconds: 1500),
          ));
          unawaited(notice.closed.then((_) { _showingNotice = false; }));
        }
        return null;
      }
      if (call.method == 'turn' && _frame != null) {
        final turn = _turn(call.arguments as Map?);
        setState(() => _frame = {..._frame!, 'turn': turn});
        return null;
      }
      if (call.method != 'frame') return null;
      final data = call.arguments as Map;
      _pages.update(data);
      if ((data['handles'] as List).isEmpty) {
        _drag = null;
        _cursor = null;
      }
      final decor = data['decor'] as Map?;
      if (decor != null) layoutReaderDecor(decor);
      final neighbor = data['neighbor'] as Map?;
      final adjacent = neighbor?['decor'] as Map?;
      if (adjacent != null) layoutReaderDecor(adjacent);
      if (!_loadingNumbers && [decor, adjacent].nonNulls.any((d) =>
          (d['slots'] as List).any((s) => s['battery'] == true))) {
        unawaited(_loadNumbers());
      }
      _syncImages([
        ...?(data['images'] as List?),
        if (neighbor != null) ...?(neighbor['images'] as List?),
      ], decor?['backgroundId'] ?? 0);
      if (!_painted) {
        _painted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _channel.invokeMethod<void>('painted');
        });
      }
      final font = data['font'] as int;
      _syncMotion(data);
      final turn = _turn(data['turn'] as Map?);
      setState(() => _frame = {...data, 'turn': turn});
      if (font == _font) return null;
      _font = font;
      _family = null;
      if (font == 0) return null;
      try {
        final bytes = await _channel.invokeMethod<Uint8List>('font', font);
        if (bytes == null || !mounted || _font != font) return null;
        final family = 'ReaderFont$font';
        final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        if (mounted && _font == font) setState(() => _family = family);
      } on PlatformException catch (error) {
        debugPrint('Reader font unavailable ${error.code}');
      }
      return null;
    });
    _channel.invokeMethod<void>('ready');
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _ink?.cancel();
    _automatic.dispose();
    _scroll.dispose();
    _reveal.dispose();
    _release.dispose();
    _syncImages(const []);
    super.dispose();
  }

  int? _drag;
  Future<(Int32List, Int32List)?>? _cursor;

  Future<(Int32List, Int32List)?> _beginCursor(int edge) async {
    final state = await _channel.invokeMethod<Int32List>('cursorDown');
    final frame = _frame;
    if (state == null || frame == null || !mounted) return null;
    return (_pages.cursor(frame, state), Int32List.fromList([...state.skip(4), edge]));
  }

  Widget _handle(ReaderHandle handle, double scale) {
    void finish(PointerEvent event) {
      if (_drag != event.pointer) return;
      _drag = null;
      final cursor = _cursor;
      _cursor = null;
      // Queue the release behind any moves received before the geometry arrived.
      cursor?.then((_) {
        if (mounted) _channel.invokeMethod<void>(event is PointerUpEvent ? 'cursorUp' : 'cursorCancel');
      });
    }

    return Positioned(
      key: ValueKey(handle.edge),
      left: handle.bounds.left / scale, top: handle.bounds.top / scale,
      width: handle.bounds.width / scale, height: handle.bounds.height / scale,
      child: Semantics(
        label: handle.label, container: true,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (_drag != null) return;
            _drag = event.pointer;
            _cursor = _beginCursor(handle.edge);
          },
          onPointerMove: (event) {
            if (_drag != event.pointer) return;
            final point = event.position * scale;
            _cursor?.then((cursor) {
              if (!mounted || cursor == null) return;
              final (rows, range) = cursor;
              if (dragCursor(rows, range, point.dx, point.dy)) _channel.invokeMethod<void>('cursorMove', range);
            });
          },
          onPointerUp: finish, onPointerCancel: finish,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _frame;
    final handles = data?['handles'] as List<ReaderHandle>? ?? const <ReaderHandle>[];
    final scale = MediaQuery.devicePixelRatioOf(context);

    final family = _family ?? switch (data?['system']) {
      1 => 'serif', 2 => 'monospace', _ => 'sans-serif',
    };
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Stack(fit: StackFit.expand, children: [
        if (data != null) CustomPaint(
          painter: ReaderTextPainter(data, family, scale, _images, _imageRevision, _release, _reveal),
          child: Stack(fit: StackFit.expand, children: [
            if (data['input'] != null) ReaderInput(channel: _channel, config: data['input'], ratio: scale,
              hit: (point) => _pages.hit(data, point.dx, point.dy),
              onDrag: _move, selectionLayout: (state) => _pages.cursor(data, state)),
            for (final handle in handles) _handle(handle, scale),
          ]),
        ),
        if (_menu) ReaderMenuPanel(handles: handles),
        if (_search) const ReaderSearchPanel(),
        if (_navigation case final int color) Positioned(
          bottom: 0, left: 0, right: 0, height: MediaQuery.viewPaddingOf(context).bottom,
          child: IgnorePointer(child: ColoredBox(color: Color(color))),
        ),
      ]),
    );
  }
}

class ReaderTextPainter extends CustomPainter {
  ReaderTextPainter(this.data, this.family, this.scale, this.images, this.imageRevision, this.release, this.reveal)
      : super(repaint: Listenable.merge([release, reveal]));
  final ValueListenable<int> reveal;
  final Animation<double> release;
  final Map data;
  final String family;
  final double scale;
  final Map<int, ui.Image?> images;
  final int imageRevision;

  @override
  void paint(Canvas canvas, Size size) {
    _paintTurn(canvas, size);
    for (final handle in data['handles'] as List<ReaderHandle>) {
      final left = handle.edge == 0;
      final top = left ? 4.0 : 4.208;
      canvas.save();
      canvas.translate(handle.bounds.left / scale, handle.bounds.top / scale);
      canvas.scale(handle.bounds.width / (24 * scale), handle.bounds.height / (24 * scale));
      if (!left) {
        canvas.translate(24, 0);
        canvas.scale(-1, 1);
      }
      final path = Path()
        ..moveTo(12, top)
        ..lineTo(20, top)
        ..lineTo(20, top + 8)
        ..cubicTo(20, top + 12.418, 16.418, top + 16, 12, top + 16)
        ..cubicTo(7.582, top + 16, 4, top + 12.418, 4, top + 8)
        ..cubicTo(4, top + 3.582, 7.582, top, 12, top)
        ..close();
      canvas.drawPath(path, Paint()..color = Color(data['accent']));
      canvas.restore();
    }
  }

  void _paintTurn(Canvas canvas, Size size) {
    final neighbor = data['neighbor'] as Map?;
    var turn = data['turn'] as Map?;
    if (neighbor == null || turn == null || turn.isEmpty) {
      _paintPage(canvas, size, data, 0);
      return;
    }
    final motion = turn['release'] as List?;
    if (motion != null) {
      final t = const Cubic(.22, 1, .36, 1).transform(release.value);
      double position(int axis) =>
          (motion[axis] as int).toDouble() + ((motion[axis + 2] as int) * t + .5).floor();
      final x = position(2);
      turn = turn['corner'] != null
          ? {...turn, 'x': x, 'y': position(3)}
          : {...turn, 'offset': x - (motion[6] as num)};
    }
    if (turn['corner'] != null) {
      paintReaderCurl(canvas, size, scale, turn, Color(data['decor']['paper']),
        () => _paintPage(canvas, size, data, 0), () => _paintPage(canvas, size, neighbor, 0));
      return;
    }
    if (turn['reveal'] == true) {
      _paintPage(canvas, size, data, 0);
      final bottom = reveal.value / scale;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width, bottom));
      _paintPage(canvas, size, neighbor, 0);
      canvas.restore();
      canvas.drawRect(Rect.fromLTWH(0, bottom - 1 / scale, size.width, 1 / scale),
        Paint()..color = Color(data['accent']));
      return;
    }
    final layers = turnLayers(turn['width'], turn['offset'], turn['forward'], turn['cover']);
    if (layers == null) {
      _paintPage(canvas, size, data, 0);
      return;
    }
    final under = turn['cover'] == true && turn['forward'] == true;
    if (under) _paintPage(canvas, size, neighbor, layers[1]);
    _paintPage(canvas, size, data, layers[0]);
    if (!under) _paintPage(canvas, size, neighbor, layers[1]);
    final shadow = layers[2];
    if (shadow >= 0) {
      final rect = Rect.fromLTWH(shadow / scale, 0, 30 / scale, size.height);
      canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(rect.centerLeft, rect.centerRight,
        const [Color(0x66111111), Color(0x00000000)]));
    }
  }

  void _paintPage(Canvas canvas, Size size, Map data, double translation) {
    final clip = data['clip'] as List;
    final selection = Paint()..color = Color(data['selection']);
    final underline = Paint()..color = Color(data['color']);
    final stroke = (data['stroke'] as num).toDouble();
    final glyphs = <(String, bool, bool), ui.Paragraph>{};
    // The layout engine and the selection cursors use physical pixels.
    canvas.save();
    canvas.scale(1 / scale);
    canvas.translate(translation, 0);
    canvas.clipRect(Offset.zero & (size * scale));
    final decor = data['decor'] as Map?;
    if (decor != null) paintReaderDecor(canvas, size * scale, decor, family, images[decor['backgroundId']]);
    canvas.translate((data['x'] as int).toDouble(), (data['y'] as int).toDouble());
    canvas.clipRect(Rect.fromLTRB(clip[0], clip[1], clip[2], clip[3]));
    for (final item in data['images'] ?? const []) {
      final image = images[item['id']];
      if (image == null) continue;
      final source = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      final target = imageRect(item, source.size);
      canvas.drawImageRect(image, source, target, Paint()
        ..isAntiAlias = data['antiAlias'] == true
        ..filterQuality = FilterQuality.low);
    }
    for (final line in data['lines'] as List<ReaderLine>) {
      final title = line.title;
      final style = data[title ? 'title' : 'body'];
      final weight = ((style['weight'] as int) ~/ 100 - 1).clamp(0, 8);
      final shift = data['halfSpacing'] == true ? (style['spacing'] as double) / 2 : 0.0;
      ui.Paragraph shape(String text, bool accent, {double? letters, double? words}) {
        final builder = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.ltr))
          ..pushStyle(ui.TextStyle(fontFamily: family, fontSize: style['size'],
            letterSpacing: letters, wordSpacing: words,
            fontWeight: FontWeight.values[weight], color: Color(data[accent ? 'accent' : 'color'])))
          ..addText(text);
        return builder.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
      }
      if (line.whole) {
        final letters = (style['spacing'] as double) + line.extra * (style['size'] as double);
        final paragraph = shape(line.text, line.reading, letters: letters, words: line.words);
        final offset = data['halfSpacing'] == true ? shift : line.offset;
        canvas.drawParagraph(paragraph, Offset(line.x + offset, line.base - paragraph.alphabeticBaseline));
        paragraph.dispose();
      }
      if (!line.whole || line.hasSelection) {
        for (var i = 0; i < line.count; i++) {
          final text = line.whole ? '' : line.word(i);
          if (text == null) continue;
          final flags = line.flags(i);
          final accent = flags & 2 != 0;
          if (text.trim().isNotEmpty) {
            final glyph = glyphs.putIfAbsent((text, title, accent), () => shape(text, accent));
            canvas.drawParagraph(glyph, Offset(line.left(i) + shift, line.base - glyph.alphabeticBaseline));
          }
          if (flags & 1 != 0) {
            canvas.drawRect(Rect.fromLTRB(line.left(i), line.top, line.right(i), line.bottom), selection);
          }
        }
      }
      if (line.underline != 0 && line.count != 0) {
        final y = line.bottom - stroke;
        underline.strokeWidth = line.underline == 2 ? stroke : 0;
        canvas.drawLine(Offset(line.left(0) + line.indentWidth, y), Offset(line.right(line.count - 1), y), underline);
      }
    }
    canvas.restore();
    for (final glyph in glyphs.values) {
      glyph.dispose();
    }
  }

  static Rect imageRect(Map item, Size source) {
    final width = item['width'] as double;
    final height = item['height'] as double;
    final drawn = item['block'] == true ? height : width / source.width * source.height;
    return Rect.fromLTWH(item['left'], item['top'] + (height - drawn) / 2, width, drawn);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final slots = data['decor']?['slots'] as List? ?? const [];
    return [
      for (final slot in slots)
        if ((slot['value'] as String).isNotEmpty && slot['width'] > 0)
          CustomPainterSemantics(
            rect: Rect.fromLTWH((slot['x'] + slot['width'] * (slot['index'] % 3) / 3) / scale,
              slot['top'] / scale, slot['width'] / 3 / scale, (slot['bottom'] - slot['top']) / scale),
            properties: SemanticsProperties(label: slot['value'], textDirection: TextDirection.ltr),
          ),
    ];
  };

  @override
  bool shouldRepaint(ReaderTextPainter oldDelegate) =>
      data != oldDelegate.data || imageRevision != oldDelegate.imageRevision || family != oldDelegate.family || scale != oldDelegate.scale;
}
