import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/manga_status.dart';

void main() {
  const channel = MethodChannel('funread/mangaStatus');
  const codec = StandardMethodCodec();
  const volumes = [
    {'id': 1, 'message': '第一卷', 'volume': true},
    {'id': 2, 'message': '第二卷', 'volume': true},
    {'id': 3, 'message': '第三卷', 'volume': true},
  ];

  test('tint matrix uses Android single precision and rejects invalid channels', () {
    final single = Float32List(1);
    for (var value = 0; value <= 255; value++) {
      final channels = [value, 255 - value, value ^ 85, value ^ 170];
      final matrix = mangaMatrix(channels);
      expect(matrix, hasLength(20));
      for (var i = 0; i < 20; i++) {
        single[0] = i % 6 == 0 ? (255 - channels[i ~/ 6]) / 255 : 0;
        expect(matrix[i], single[0]);
      }
    }
    expect(() => mangaMatrix([0, 0, 0, -1]), throwsFormatException);
    expect(() => mangaMatrix([0, 256, 0, 0]), throwsFormatException);
  });

  test('comic filter layers preserve gray alpha and apply the ink cutoff after desaturation', () {
    expect(mangaTones(-1), isEmpty);
    final gray = mangaTones(-2).single;
    expect(gray[18], 1);
    expect(gray[0], closeTo(.299, .00001));
    final ink = mangaTones(128);
    expect(ink, hasLength(2));
    expect(ink.first[0], closeTo(.213, .00001));
    expect(ink.last[0] * 127 + ink.last[4], 0);
    expect(ink.last[0] * 128 + ink.last[4], 255);
    expect(ink.last[19], 255);
  });

  for (final horizontal in [true, false]) {
    testWidgets('comic centers chapter, prepends without moving, seeks and retries ($horizontal)', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const menu = MethodChannel('funread/readerMenu');
      messenger.setMockMethodCallHandler(menu, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(menu, null));
      final calls = <MethodCall>[];
      final state = <String, Object>{
        'revision': 1, 'loading': false, 'hidden': true, 'current': 2, 'jump': 1,
        'horizontal': horizontal, 'snap': horizontal, 'instant': true, 'disableScale': true,
        'tail': 'end', 'filter': -1, 'mode': 0, 'millis': 0, 'color': '',
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'rows': volumes.sublist(1), 'state': state, 'background': 0xff141414};
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> send(String method, Object argument) async {
        await messenger.handlePlatformMessage(channel.name,
          codec.encodeMethodCall(MethodCall(method, argument)), (_) {});
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const MaterialApp(home: MangaStatusPanel()));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('第二卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 2, 'jump': 1});
      await send('rows', volumes);
      expect(tester.getCenter(find.text('第二卷')), const Offset(400, 300));
      await send('scroll', -1);
      expect(tester.getCenter(find.text('第一卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 1, 'jump': 1});
      await send('state', {...state, 'revision': 2, 'jump': 2, 'current': 3});
      expect(tester.getCenter(find.text('第三卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 3, 'jump': 2});
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'tap');
      await send('rows', [{'id': 3, 'last': true}]);
      expect(find.text('重新加载'), findsOneWidget);
      final first = calls.last.arguments['token'];
      await send('state', {...state, 'revision': 3, 'jump': 2, 'current': 3, 'filter': 128});
      expect(calls.where((call) => call.method == 'image'), hasLength(1));
      await tester.tap(find.text('重新加载'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'image');
      expect(calls.last.arguments['token'], isNot(first));
      expect(calls.last.arguments['id'], 3);
    });
  }
}
