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
    const actions = ['timer', 'mode', 'slower', 'prev', 'play', 'pause', 'next', 'faster', 'chapters', 'LIST_END_STOP'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'secondary': 0xff222222, 'accent': 0xff006622,
          'labels': {'minutes': '%d min', for (final key in actions) key: key},
          'icons': {for (final key in actions) key: pixel},
          'values': {'title': '音频', 'duration': 4200000, 'durationText': '1:10:00', 'prev': false,
            'position': 12345, 'positionText': '00:12', 'buffer': 23456},
        };
      }
      calls.add(call);
      if (call.method == 'timer') return 15;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SizedBox(width: 320, child: AudioScreen())));
    await tester.pumpAndSettle();
    Slider seek() => tester.widget<Slider>(find.byType(Slider).first);
    expect(seek().secondaryTrackValue, 23456);
    expect(find.text('00:12'), findsOneWidget);
    seek().onChanged!(3661987);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('update', {'position': 20000, 'positionText': '00:20', 'playing': true})), null);
    await tester.pumpAndSettle();
    expect(find.text('1:01:01'), findsOneWidget);
    expect(seek().value, 3661987);
    expect(calls, isEmpty);
    seek().onChangeEnd!(3661987);
    expect(calls.single.arguments, 3661987);
    await tester.longPress(find.byTooltip('pause'));
    expect(calls.last.method, 'stop');
    await tester.tap(find.byTooltip('timer'));
    await tester.pumpAndSettle();
    expect(find.text('15 min'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider).last).onChanged!(34);
    await tester.pump();
    expect(find.text('34 min'), findsOneWidget);
    expect(calls.last.method, 'minutes');
    expect(calls.last.arguments, 34);
  });
}
