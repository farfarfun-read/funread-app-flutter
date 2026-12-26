import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/reader_decor.dart';
import 'package:funread_app_flutter/reader_surface.dart';
import 'package:funread_app_flutter/reader_curl.dart';

void main() {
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
        return [
          Float32List.fromList([-1, 0, 48, 0, 0, 0, 40, 1, 4, 0, 50, 50, 100, 100, 150, 150, 200]),
          Int32List.fromList([0, 0, 0, 0, 0, 3]),
        ];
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
      'lines': [
        {'top': 12.0, 'base': 36.0, 'bottom': 44.0, 'left': 10.0, 'right': 100.0,
          'runs': ['字', '𠮷', '字'], 'title': true, 'underline': 2,
          'positions': <double>[10, 40, 3, 40, 70, 0, 70, 100, 2]},
      ],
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
    frame['lines'] = [
      {'text': 'office 字', 'accent': true, 'start': 10.0, 'offset': -1.0, 'extra': .1,
        'words': 3.0, 'runs': [], 'positions': [25.0, 40.0, 1.0],
        'top': 12.0, 'base': 36.0, 'bottom': 44.0},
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
    frame['handles'] = [[0, 24.0, 40.0, 48, 48, '开始'], [1, 96.0, 40.0, 48, 48, '结束']];
    await send();
    expect(painted, paints
      ..path(color: const Color(0xff990000))
      ..path(color: const Color(0xff990000)));
    expect(find.semantics.byLabel('开始').evaluate(), hasLength(1));
    expect(find.semantics.byLabel('结束').evaluate(), hasLength(1));
    final ratio = tester.view.devicePixelRatio;
    final drag = await tester.startGesture(const Offset(48, 64) / ratio);
    await drag.moveTo(const Offset(120, 70) / ratio);
    await drag.up();
    await tester.pump();
    final cursor = calls.where((c) => c.method.startsWith('cursor')).toList();
    expect(cursor.map((c) => c.method), ['cursorDown', 'cursorMove', 'cursorUp']);
    expect(cursor[1].arguments, [0, 0, 3, 0, 0, 3, 0]);
    final endDrag = await tester.startGesture(const Offset(120, 64) / ratio);
    await endDrag.cancel();
    await tester.pump();
    expect(calls.last.method, 'cursorCancel');
    frame['handles'] = [];
    await send();
    expect(painted, isNot(paints..path()));
    frame['images'] = [{'id': 3}];
    await send();
    await send();
    expect(calls.where((call) => call.method == 'image'), hasLength(1));
    frame['images'] = [];
    frame['lines'] = [];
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
