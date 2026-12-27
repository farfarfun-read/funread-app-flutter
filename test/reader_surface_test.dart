import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/reader_decor.dart';
import 'package:funread_app_flutter/reader_pages.dart';
import 'package:funread_app_flutter/reader_surface.dart';
import 'package:funread_app_flutter/reader_curl.dart';

int _bits(double value) => Int32List.sublistView(Float32List.fromList([value])).first;

List<Object> _layout(String text, int kind, List<int> ends, {List<double> edges = const [10, 40, 70, 100]}) =>
    [text, Int32List.fromList([
      1, 0, _bits(44), 0, 1, _bits(12), _bits(36), _bits(44),
      ~0, text.length, kind,
      if (kind == 8) ...[_bits(10), _bits(40)] else ...[
        _bits(10), 0, 0, _bits(3), _bits(.1), _bits(-1), 0, ends.length,
        for (var i = 0; i < ends.length; i++) ...[ends[i], _bits(edges[i]), _bits(edges[i + 1])],
      ],
    ])];

Map<String, Object> _page(int id, {List<int> images = const [], double offset = 0}) => {
  'id': id, 'offset': offset, 'message': false, 'first': 1, 'last': 0, 'highlight': 0, 'images': images,
};

void main() {
  test('selection uses the original page indexes, fractional offsets and inline image columns', () {
    final pages = ReaderPages();
    final frame = {
      'clip': <double>[0, 0, 400, 400], 'ink': false, 'optimize': true, 'underline': false,
      'wordSpacing': true, 'layouts': {1: _layout('字▩字', 6, [1, ~2, 3])},
      'pages': [{..._page(1, images: [42], offset: 23.5), 'index': 1}],
    };
    pages.update(frame);
    final layout = pages.cursor(frame, Int32List.fromList([-1, 10, 24, 400]));
    final range = Int32List.fromList([0, 0, 2, 0, 0, 2, 2]);
    expect(dragCursor(layout, range, 20, 45.5), isFalse);
    expect(dragCursor(layout, range, 55, 46), isFalse);
    expect(dragCursor(layout, range, 85, 46), isTrue);
    expect(range, [0, 0, 2, 1, 0, 2, 2]);
  });

  test('presses use the painted layout, clipping, image order and original relative page number', () {
    final pages = ReaderPages();
    final frame = <String, dynamic>{
      'decor': {'frame': [10]}, 'visibleHeight': 100,
      'clip': [10, 0, 90, 105], 'ink': false, 'optimize': true, 'underline': false,
      'wordSpacing': true, 'layouts': {7: _layout('▩字▩', 6, [~1, 2, ~3]), 8: _layout(' ', 8, [])},
      'pages': [
        {..._page(7, images: [42, 43], offset: 23.5), 'index': 1, 'half': -1},
        {..._page(8, images: [44], offset: 62), 'index': 2, 'half': -1},
      ],
    };
    pages.update(frame);
    expect(pages.hit(frame, 20, 45.5), isNull);
    expect(pages.hit(frame, 20, 46), [7, 1, 0, 0, 1]);
    expect(pages.hit(frame, 40, 46), isNull);
    expect(pages.hit(frame, 55, 46), [7, 1, 0, 1, 0]);
    expect(pages.hit(frame, 85, 46), [7, 1, 0, 2, 2]);
    expect(pages.hit(frame, 90, 46), isNull);
    expect(pages.hit(frame, 20, 85), [8, 2, 0, 0, 1]);
    expect(pages.hit(frame, 20, 85, drag: true), isNull);
    frame['visibleHeight'] = 62;
    expect(pages.hit(frame, 20, 85), isNull);
  });

  test('handles span a line ending and a block image on the next page', () {
    final pages = ReaderPages();
    final frame = <String, dynamic>{
      'decor': {'frame': [7]}, 'handleStyle': [24, 'start', 'end', false],
      'clip': [0, 0, 400, 400], 'ink': false, 'optimize': true, 'underline': false,
      'wordSpacing': true, 'layouts': {1: _layout('abc', 2, [1, 2, 3]), 2: _layout(' ', 8, [])},
      'pages': [
        {..._page(1, offset: -1.5), 'highlight': 1, 'range': Int32List.fromList([0, 0, 0, 3, 1, 0, -1])},
        {..._page(2, offset: 43, images: [9]), 'highlight': 1, 'range': Int32List.fromList([1, 0, 0, 3, 1, 0, -1])},
      ],
    };
    pages.update(frame);
    final handles = frame['handles'] as List<ReaderHandle>;
    expect(handles.first.lineTop, 17.5);
    expect(handles.first.bounds, const Rect.fromLTWH(76, 49.5, 24, 24));
    expect(handles.last.bounds, const Rect.fromLTWH(10, 94, 24, 24));
    frame['layouts'] = {};
    frame['handleStyle'][3] = true;
    pages.update(frame);
    expect((frame['handles'] as List<ReaderHandle>).first.bounds.left, 46);
  });

  test('visible columns include both handles and omit unselected pages and image-only hits', () {
    final pages = ReaderPages();
    final frame = <String, dynamic>{
      'clip': [0, 0, 400, 400], 'ink': true, 'optimize': true, 'underline': false,
      'wordSpacing': true, 'layouts': {1: _layout('字▩字', 6, [1, ~2, 3])},
    };
    for (final start in [-1, 0, 1, 2, 3]) {
      for (final end in [-1, 0, 1, 2, 3]) {
        frame['pages'] = [
          for (var index = 0; index < 3; index++) {
            ..._page(1, images: [41 + index]), 'highlight': 3,
            'range': Int32List.fromList([index, 1, 0, start, 1, 0, end]),
          },
        ];
        pages.update(frame);
        frame['layouts'] = {};
        final lines = frame['lines'] as List<ReaderLine>;
        expect(lines.first.hasSelection || lines.last.hasSelection, isFalse);
        final line = lines[1];
        for (var column = 0; column < 3; column++) {
          expect(line.flags(column), column >= start && column <= end ? 3 : 0);
        }
        expect(line.underline, line.flags(0) != 0 || line.flags(2) != 0 ? 2 : 0);
      }
    }
  });

  test('screen and capture share all 1024 shaping and underline decisions', () {
    for (var flags = 0; flags < 1024; flags++) {
      bool bit(int i) => flags & (1 << i) != 0;
      final whole = bit(0) && !bit(1) && bit(2) && !bit(3) && bit(4) && !bit(6);
      final stroke = bit(7) && (bit(5) || bit(6)) ? 2 : bit(8) && !bit(9) ? 1 : 0;
      final style = readerLineStyle(bit(0), bit(1), bit(2), bit(3), bit(4), bit(5), bit(6), bit(7), bit(8), bit(9));
      expect(style & 1 != 0, whole);
      expect(style >> 1, stroke);
    }
  });

  test('one cached layout can scroll, reveal images and highlight a UTF-16 cluster after an image', () {
    final pages = ReaderPages();
    final page = _page(7, images: [89]);
    final view = <String, dynamic>{
      'layouts': {7: _layout('甲▩𠮷', 6, [1, ~2, 4])}, 'pages': [page],
      'clip': [0, 0, 320, 100], 'wordSpacing': true, 'optimize': true, 'ink': true, 'underline': false,
    };
    pages.update(view);
    final line = view['lines'].single as ReaderLine;
    expect(line.whole, isFalse);
    expect([line.word(0), line.word(1), line.word(2)], ['甲', null, '𠮷']);
    expect(view['images'].single, {
      'id': 89, 'left': 40.0, 'top': 12.0, 'width': 30.0, 'height': 32.0, 'block': false,
    });
    pages.update(view..addAll({'layouts': {}, 'pages': [{...page, 'offset': -45.0}]}));
    expect(view['lines'], isEmpty);
    expect(view['images'], isEmpty);
    pages.update(view..addAll({'layouts': {}, 'pages': [
      {...page, 'highlight': 2, 'range': Int32List.fromList([0, 0, 0, 2, 0, 0, 2]), 'offset': -10.0},
    ]}));
    final marked = view['lines'].single as ReaderLine;
    expect(marked.flags(2), 2);
    expect(marked.underline, 2);
    expect(marked.top, 2);
    expect(marked.base, 26);
  });

  test('footer positions follow insets, ignore unbound slots and retain the numeral font', () {
    final decor = <String, dynamic>{
      'width': 180, 'height': 300, 'left': 13, 'divider': 42,
      'layout': Int32List.fromList([1, 2, 0, -1, 0, 3, 0, 1]),
      'frame': Int32List.fromList([5, 5, 36, 2, 32, ...List.filled(20, 0), 0, -30, 17, 24]),
      'padding': [0, 0, 10, 30, 3, 4, 6],
      'labels': ['', 'title', 'time', '81'], 'sizes': [13.0, 11.0], 'color': 43,
    };
    layoutReaderDecor(decor);
    expect(decor['rules'], [[13, 264, 193, 266, 42]]);
    expect(decor['slots'].single, {
      'index': 5, 'value': '81', 'battery': true, 'size': 11.0, 'color': 43,
      'x': 27, 'top': 270, 'base': 287, 'bottom': 294, 'width': 130,
    });
  });

  test('curl paints the reflected face last and ignores singular corners', () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final order = <int>[];
    var x = 240.0;
    expect(curlGeometry({'width': 320, 'corner': [320, 0], 'x': x, 'y': 60.0}).take(5),
      [240, 60, 100, 226.25, 0]);
    expect(turnLayers(300, -40, true, true), [-40, 0, 260]);
    expect(turnLayers(300, 40, true, true), isNull);
    expect(turnLayers(300, 40, false, false), [40, -260, -1]);
    void draw(bool forward) {
      paintReaderCurl(canvas, const Size(320, 640), 1,
        {'width': 320, 'x': x, 'y': 60.0, 'forward': forward, 'corner': [320, 0]}, Colors.white,
        () => order.add(0), () => order.add(1));
    }
    draw(true);
    draw(false);
    x = 320;
    draw(true);
    expect(order, [0, 1, 0, 1, 0, 1, 0]);
    recorder.endRecording().dispose();
  });

  test('inline graphics preserve aspect ratio even when taller than the line', () {
    const source = Size(10, 20);
    const image = {'left': 5.0, 'top': 30.0, 'width': 30.0, 'height': 20.0};
    expect(ReaderTextPainter.imageRect(image, source), const Rect.fromLTWH(5, 10, 30, 60));
    expect(ReaderTextPainter.imageRect({...image, 'block': true}, source), const Rect.fromLTWH(5, 30, 30, 20));
  });


  testWidgets('page boundary notice ignores repeats, hides on menu and expires', (tester) async {
    const channel = MethodChannel('funread/readerSurface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ReaderSurface()));
    Future<void> notice(String? message) async {
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('notice', message)), (_) {});
      await tester.pumpAndSettle();
    }
    await notice('First');
    await notice('Last');
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Last'), findsNothing);
    await notice(null);
    expect(find.text('First'), findsNothing);
    await notice('Last');
    expect(find.text('Last'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Last'), findsNothing);
  });

  testWidgets('reader paints positioned glyphs, selections and ink lines at physical offsets', (tester) async {
    const channel = MethodChannel('funread/readerSurface');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'cursorDown') {
        return Int32List.fromList([-1, 29, 48, 400, 0, 0, 2, 0, 0, 3]);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ReaderSurface()));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'ready');
    const style = {'size': 30.0, 'weight': 400, 'spacing': 2.0};
    final frame = {
      'font': 1, 'system': 2, 'body': style, 'title': style, 'x': 4, 'y': 32,
      'color': 0xff121212, 'accent': 0xff990000, 'selection': 0x3300ff00,
      'stroke': 2, 'halfSpacing': true, 'clip': <double>[0, 0, 400, 400],
      'wordSpacing': true, 'optimize': true, 'ink': true, 'underline': false,
      'layouts': {1: _layout('字𠮷字', 3, [1, 3, 4])},
      'pages': [{..._page(1), 'highlight': 3, 'range': Int32List.fromList([0, 0, 0, 0, 0, 0, 0])}],
    };
    Future<void> send() async {
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('frame', frame)), (_) {});
      await tester.pumpAndSettle();
    }
    await send();
    final painted = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ReaderTextPainter);
    expect(painted, findsOneWidget);
    expect((tester.widget<CustomPaint>(painted).painter as ReaderTextPainter).family, 'monospace');
    expect(painted, paints
      ..rect(rect: const Rect.fromLTRB(10, 12, 40, 44), color: const Color(0x3300ff00))
      ..line(p1: const Offset(10, 42), p2: const Offset(100, 42), strokeWidth: 2));
    await send();
    expect(calls.map((call) => call.method), ['ready', 'font', 'painted']);
    frame['ink'] = false;
    frame['layouts'] = {2: _layout('office 字', 2, [1, 2, 3, 8], edges: [10, 25, 40, 100, 200])};
    frame['pages'] = [
      {..._page(2), 'first': 0, 'last': 0, 'highlight': 1, 'range': Int32List.fromList([0, 0, 0, 1, 0, 0, 1])},
    ];
    await send();
    expect(painted, paints
      ..paragraph()
      ..rect(rect: const Rect.fromLTRB(25, 12, 40, 44)));
    frame['decor'] = {
      'paper': 0xffeeeeee, 'backgroundId': 0, 'divider': 0xff222222, 'left': 0,
      'width': 300, 'height': 600, 'layout': [7, 1, 8, 0, 0, 0, 1, 0],
      'frame': [29, 30, 0, 0, 4, for (var i = 0; i < 6; i++) ...[0, 0, 21, 28]],
      'padding': [1, 19, 0, 0, 3, 4, 6],
      'labels': ['', '第十章', '', '', '', '', '', '书名', '10:50  80'],
      'sizes': [12.0, 12.0], 'color': 0xff111111, 'inset': 2, 'border': 1.0,
    };
    await send();
    expect(painted, paints
      ..rect(color: const Color(0xffeeeeee))
      ..rect(rect: const Rect.fromLTRB(0, 29, 300, 30))
      ..rect(style: PaintingStyle.stroke, color: const Color(0xff111111)));
    for (final label in ['书名', '第十章', '10:50  80']) {
      expect(find.semantics.byLabel(label).evaluate(), hasLength(1));
    }
    expect(calls.last.method, 'numbers');
    frame['handleStyle'] = [48, '开始', '结束', false];
    frame['pages'] = [
      {..._page(2), 'index': 0, 'highlight': 1, 'range': Int32List.fromList([0, 0, 0, 2, 0, 0, 3])},
    ];
    await send();
    expect(painted, paints
      ..path(color: const Color(0xff990000))
      ..path(color: const Color(0xff990000)));
    expect(find.semantics.byLabel('开始').evaluate(), hasLength(1));
    expect(find.semantics.byLabel('结束').evaluate(), hasLength(1));
    final ratio = tester.view.devicePixelRatio;
    final drag = await tester.startGesture(const Offset(16, 97) / ratio);
    await drag.moveTo(const Offset(120, 100) / ratio);
    await drag.up();
    await tester.pump();
    final cursor = calls.where((c) => c.method.startsWith('cursor')).toList();
    expect(cursor.map((c) => c.method), ['cursorDown', 'cursorMove', 'cursorUp']);
    expect(cursor[1].arguments, [0, 0, 3, 0, 0, 3, 0]);
    final endDrag = await tester.startGesture(const Offset(224, 97) / ratio);
    await endDrag.cancel();
    await tester.pump();
    expect(calls.last.method, 'cursorCancel');
    frame.remove('handleStyle');
    await send();
    expect(painted, isNot(paints..path()));
    frame['layouts'] = {3: _layout(' ', 8, [])};
    frame['pages'] = [_page(3, images: [3])];
    await send();
    await send();
    expect(calls.where((call) => call.method == 'image'), hasLength(1));
    frame['layouts'] = {};
    frame['pages'] = [];
    await send();
    expect(painted, isNot(paints..line()));
    frame['decor'] = {...frame['decor'] as Map, 'frame': List.filled(29, 0), 'layout': List.filled(8, 0)};
    final other = {...frame, 'decor': {...frame['decor'] as Map, 'paper': 0xff998877}};
    frame['neighbor'] = other;
    frame['turn'] = {'forward': true, 'mode': 0, 'width': 300, 'height': 600, 'speed': 0,
      'id': 1, 'press': [260.0, 60.0], 'drag': [1, 220.0, 50.0, 180.0, 50.0]};
    await send();
    expect(painted, paints
      ..rect(color: const Color(0xff998877))
      ..rect(color: const Color(0xffeeeeee)));
    Future<void> turn(Map data) async {
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('turn', data)), (_) {});
      await tester.pump();
    }
    final cover = {...frame['turn'] as Map, 'speed': 174};
    final curl = {...cover, 'id': 2, 'mode': 2, 'speed': 94};
    expect(turnFrame(cover)['release'], [1, 150, 180, 50, -260, 0, 220.0]);
    expect(turnFrame(curl)['release'], [2, 150, 180, 50, -480, -49, 220.0]);
    await turn(cover);
    await tester.pump(const Duration(milliseconds: 50));
    await turn(curl);
    await tester.pump(const Duration(milliseconds: 100));
    await turn(curl);
    await tester.pump(const Duration(milliseconds: 60));
    await turn(curl);
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'settled').map((c) => c.arguments), [2]);
    final reversed = {...cover, 'id': 3, 'speed': 750, 'drag': [2, 220.0, 50.0, 180.0, 50.0]};
    expect(turnFrame(reversed)['release'], [3, 100, 180, 50, 40, 0, 220.0]);
    await turn(reversed);
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'settled').map((c) => c.arguments), [2, 3]);
    await turn({...cover, 'id': 4, 'speed': 116});
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('turn', {'reveal': true})), (_) {});
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'settled').map((c) => c.arguments), [2, 3]);
    Future<void> motion(List? automatic, [List? scroll]) async {
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('frame', {
          ...frame, 'turn': {'reveal': true}, 'automatic': automatic, 'scroll': scroll,
        })), (_) {});
      await tester.pump();
    }
    await motion([1, 0, 1, 400, 1, false]);
    await tester.pump(const Duration(milliseconds: 200));
    await motion([2, 0, 2, 400, 1, false]);
    await tester.pump(const Duration(seconds: 2));
    expect(calls.where((call) => call.method == 'automatic'), isEmpty);
    final painter = tester.widget<CustomPaint>(painted).painter as ReaderTextPainter;
    expect(painter.reveal.value, 80);
    expect(painted, paints
      ..rect(color: const Color(0xffeeeeee))
      ..rect(color: const Color(0xff998877))
      ..rect(color: const Color(0xff990000)));
    await motion([3, 0, 1, 400, 1, false]);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(seconds: 2));
    await motion([4, 1, 1, 400, 1, true]);
    await tester.pump(const Duration(milliseconds: 100));
    await motion([5, 2, 3, 400, 1, false]);
    await tester.pump(const Duration(milliseconds: 500));
    await motion([6, 2, 4, 400, 1, false]);
    await tester.pump(const Duration(seconds: 2));
    await motion([7, 2, 3, 400, 1, false]);
    await tester.pump(const Duration(seconds: 2));
    expect(calls.where((c) => c.method == 'automatic').map((c) => c.arguments),
      [[3, 0], [4, 40], [7, 0]]);
    await motion(null, [8, 500, -300, true]);
    await tester.pump(const Duration(milliseconds: 250));
    await motion(null, [8, 500, -300, true]);
    await tester.pump(const Duration(milliseconds: 250));
    await motion(null, [9, 0, 400, false]);
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'scroll').map((c) => c.arguments),
      [[8, flingPixels(.5, -300), false], [8, -300, true], [9, 400, true]]);
  });
}
