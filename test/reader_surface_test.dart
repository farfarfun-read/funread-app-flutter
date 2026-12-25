import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_surface.dart';

void main() {
  test('inline graphics preserve aspect ratio even when taller than the line', () {
    const source = Size(10, 20);
    const image = {'left': 5.0, 'top': 30.0, 'width': 30.0, 'height': 20.0};
    expect(ReaderTextPainter.imageRect(image, source), const Rect.fromLTWH(5, 10, 30, 60));
    expect(ReaderTextPainter.imageRect({...image, 'block': true}, source), const Rect.fromLTWH(5, 30, 30, 20));
  });


  testWidgets('reader paints positioned glyphs, selections and ink lines at physical offsets', (tester) async {
    const channel = MethodChannel('funread/readerSurface');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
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
          'runs': ['字', '𠮷', '字'], 'title': true, 'ink': true,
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
    expect(calls.map((call) => call.method), ['ready', 'font']);
    frame['images'] = [{'id': 3}];
    await send();
    await send();
    expect(calls.where((call) => call.method == 'image'), hasLength(1));
    frame['images'] = [];
    frame['lines'] = [];
    await send();
    expect(painted, isNot(paints..line()));
  });
}
