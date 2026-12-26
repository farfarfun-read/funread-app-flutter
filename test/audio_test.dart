import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/audio.dart';

void main() {
  testWidgets('audio seek keeps milliseconds during updates and timer sends each change', (tester) async {
    const channel = MethodChannel('funread/audio');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const actions = ['changeSource', 'more', 'login', 'copyUrl', 'editSource', 'wakeLock', 'log', 'timer', 'mode', 'slower', 'prev', 'play', 'pause', 'next', 'faster', 'chapters', 'LIST_END_STOP'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return pixel;
      if (call.method == 'config') {
        return {
          'text': 0xff222222, 'background': 0xffffffff, 'secondary': 0xff222222, 'accent': 0xff006622,
          'labels': {'minutes': '%d min', for (final key in actions) key: key},
          'icons': {for (final key in actions) key: pixel},
          'values': {'book': 'Book', 'speed': 1.1, 'title': '音频', 'duration': 4200000, 'prev': false,
            'position': 12345, 'buffer': 23456, 'track': 1},
        };
      }
      calls.add(call);
      if (call.method == 'menu') return {'login': calls.where((c) => c.method == 'menu').length > 1, 'wakeLock': true};
      if (call.method == 'timer') return 15;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AudioScreen()));
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && find.byTooltip('play').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.descendant(of: find.byType(ClipOval), matching: find.byType(Image)), findsOneWidget);
    expect(tester.getCenter(find.text('音频')).dx, 160);
    expect(tester.getSize(find.byTooltip('play')).width, 56);
    expect(tester.getCenter(find.byTooltip('play')).dx, 182);
    expect(tester.getSize(find.byType(Slider)).height, 25);
    Slider seek() => tester.widget<Slider>(find.byType(Slider).first);
    expect(seek().secondaryTrackValue, 23456);
    expect(find.text('1.1X'), findsOneWidget);
    expect(find.text('1:10:00'), findsOneWidget);
    expect(find.text('00:12'), findsOneWidget);
    seek().onChanged!(3661987);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('update', {'position': 20000, 'playing': true})), null);
    await tester.pumpAndSettle();
    expect(find.text('1:01:01'), findsOneWidget);
    expect(seek().value, 3661987);
    expect(calls, isEmpty);
    seek().onChangeEnd!(3661987);
    expect(calls.single.arguments, {'track': 1, 'position': 3661987});
    final previous = seek();
    previous.onChanged!(420000);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('update', {'track': 2, 'position': 4000})), null);
    await tester.pumpAndSettle();
    previous.onChangeEnd!(420000);
    await tester.pump();
    expect(seek().value, 4000);
    expect(calls, hasLength(1));
    await tester.longPress(find.byTooltip('pause'));
    expect(calls.last.method, 'stop');
    tester.view.padding = FakeViewPadding(bottom: 48 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await tester.pump();
    await tester.tap(find.byTooltip('timer'));
    await tester.pumpAndSettle();
    expect(find.text('15 min'), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(Slider).last).dy, lessThan(640 - 48 - 56));
    tester.widget<Slider>(find.byType(Slider).last).onChanged!(34);
    await tester.pump();
    expect(find.text('34 min'), findsOneWidget);
    expect(calls.last.method, 'minutes');
    expect(calls.last.arguments, 34);
    await tester.tapAt(const Offset(80, 200));
    await tester.pumpAndSettle();
    await tester.drag(find.byTooltip('faster'), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('pause')).dx, 182);
    await tester.binding.setSurfaceSize(const Size(400, 640));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('pause')).dx, 200);
    await tester.tap(find.byTooltip('chapters'));
    expect(calls.last.method, 'chapters');
    expect(find.text('Book'), findsOneWidget);
    await tester.tap(find.byTooltip('changeSource'));
    expect(calls.last.method, 'changeSource');
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    expect(find.text('login'), findsNothing);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(find.text('wakeLock'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'wakeLock');
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('login'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'login');
    await tester.tap(find.byType(BackButton));
    expect(calls.last.method, 'back');
  });
}
