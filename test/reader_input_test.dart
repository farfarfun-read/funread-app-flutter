import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_input.dart';

void main() {
  const channel = MethodChannel('funread/readerSurface');
  final movements = <List>[];
  final calls = <MethodCall>[];
  late Completer<Int32List?> selection;

  Future<void> open(WidgetTester tester, {int mode = 0, bool selected = false}) async {
    movements.clear();
    calls.clear();
    selection = Completer<Int32List?>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'hold') return selection.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(ReaderInput(channel: channel, ratio: 2, config: [mode, 8, 100, selected],
      hit: (point) => Int32List.fromList([42, 0, point.dy.toInt(), point.dx.toInt(), 0]),
      selectionLayout: (state) {
        int bits(double v) => Int32List.sublistView(Float32List.fromList([v])).first;
        final page = [
          1, 0, bits(165), 0, 1, bits(100), bits(140), bits(165),
          0, 3, 2, 0, 0, 0, 0, 0, 0, 0, 3,
          1, bits(60), bits(100), 2, bits(100), bits(140), 3, bits(140), bits(180),
        ];
        return Int32List.fromList([...state.take(3), 0, 0, page.length, ...page]);
      },
      onDrag: (drag) { if (drag != null) movements.add(drag); }));
  }

  Iterable<String> actions() => calls.map((call) => call.method);

  testWidgets('tap, clearing a selection, and a cancelled press stay distinct', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(50, 60));
    await finger.moveBy(const Offset(4, 4));
    await finger.up();
    expect(actions(), ['press', 'tap']);
    expect(calls.first.arguments, [100.0, 120.0]);
    expect(calls.last.arguments, [42, 0, 120, 100, 0]);
    await open(tester, selected: true);
    await tester.tapAt(const Offset(50, 60));
    expect(actions(), ['press']);
    await open(tester);
    final next = await tester.startGesture(const Offset(50, 60));
    await next.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(actions(), ['press', 'cancelGesture']);
  });

  testWidgets('long press waits for the text hit before applying a drag and opening the menu', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(80, 60));
    await tester.pump(const Duration(milliseconds: 599));
    expect(actions(), ['press']);
    await tester.pump(const Duration(milliseconds: 1));
    await finger.moveBy(const Offset(-40, 15));
    await finger.up();
    expect(actions(), ['press', 'hold']);
    expect(calls.last.arguments, [42, 0, 120, 160, 0]);
    selection.complete(Int32List.fromList([-1, 0, 20, 400, 0, 0, 2, 0, 0, 2]));
    await tester.pump();
    expect(actions(), ['press', 'hold', 'cursorMove', 'selectionMenu']);
    expect(calls[2].arguments, [0, 0, 0, 0, 0, 1, 2]);
  });

  testWidgets('a cancelled image hold never starts a text drag', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(80, 60));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.cancel();
    selection.complete(null);
    await tester.pump();
    expect(actions(), ['press', 'hold', 'cancelGesture']);
  });

  testWidgets('horizontal turns preserve summed positions and a reversed release', (tester) async {
    await open(tester, mode: 2);
    final finger = await tester.startGesture(const Offset(150, 60));
    await finger.moveTo(const Offset(125, 65));
    await finger.moveTo(const Offset(70, 70));
    await finger.moveTo(const Offset(145, 65));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(actions(), ['press', 'preview', 'release']);
    expect(calls[1].arguments, [1, 250.0, 130.0, 250.0, 130.0]);
    expect(movements, hasLength(3));
    expect(movements[1], [1, 250.0, 130.0, 140.0, 140.0]);
    expect(movements.last, [2, 250.0, 130.0, 290.0, 130.0]);
    expect(calls.last.arguments, movements.last);

    await open(tester);
    final first = await tester.startGesture(const Offset(100, 60), pointer: 12);
    final second = await tester.startGesture(const Offset(120, 80), pointer: 13);
    await first.moveTo(const Offset(80, 60));
    await second.up();
    await first.up();
    expect(calls[1].arguments, [-1, 160.0, 120.0, 400.0, 280.0]);
    expect(actions(), ['press', 'preview', 'release']);
  });

  testWidgets('scroll retains fractions and resets its origin when another finger touches', (tester) async {
    await open(tester, mode: 3);
    final first = await tester.startGesture(const Offset(20, 120), pointer: 9);
    await first.moveTo(const Offset(20, 110));
    await first.moveTo(const Offset(20, 100.25));
    await first.moveTo(const Offset(20, 100));
    final second = await tester.startGesture(const Offset(90, 80), pointer: 10);
    await second.moveTo(const Offset(90, 78));
    await second.up();
    await first.moveTo(const Offset(20, 98));
    await first.up();
    expect(calls.where((c) => c.method == 'dragScroll').map((c) => c.arguments), [
      [-20, true, true], [-19, false, true], [-1, false, true],
      [-4, false, true], [-4, false, true],
    ]);
    expect(calls.last.method, 'release');
    expect((calls.last.arguments as List).first, 196);
  });

  testWidgets('a replaced surface cancels its pending long press', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(30, 10));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    expect(actions(), ['press']);
  });
}
