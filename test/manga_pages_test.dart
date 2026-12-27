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

  final single = Float32List(1);
  double f32(double x) {
    single[0] = x;
    return single[0];
  }
  double below(double x) {
    single[0] = x;
    final bits = single.buffer.asUint32List();
    bits[0] = x == 0 ? 0x80000001 : bits[0] - 1;
    return single[0];
  }

  test('comic taps preserve physical pixel boundaries and zoom clamps each axis', () {
    for (final size in [0.0, 320.0, 1081.0]) {
      final a = f32(size * f32(.33));
      final b = f32(size * f32(.66));
      final points = [-1.0, 0.0, below(a), a, below(b), b, size, double.nan];
      for (final x in points) {
        for (final y in points) {
          for (final disabled in [true, false]) {
            final expected = x >= a && x < b && y >= a && y < b ? 0
                : !disabled && x >= 0 && x < a && y >= b && y < size ? 1
                : !disabled && x >= b && x < size && y >= b && y < size ? 2 : -1;
            expect(mangaTap(x, y, size, size, 1, disabled), expected);
          }
        }
      }
      for (final scale in [.5, f32(.91), 1.0, 1.5, 3.0]) {
        final half = f32(size / scale.clamp(0.0, 1.0)) ~/ 2;
        final limit = half * (scale - 1);
        for (final offset in [-2000.0, -1.0, 0.0, 125.0, 2000.0]) {
          expect(mangaPan(scale, half, size ~/ 2, offset),
            scale < 1 ? size ~/ 2 - half : offset.clamp(-limit, limit));
        }
      }
    }
    expect(mangaTap(99, 199, 100, 200, 2.75, false), 2);
  });

  test('comic timers, snap and filters follow the menu and activity state', () {
    for (var mode = 0; mode <= 2; mode++) {
      for (var mask = 0; mask < 64; mask++) {
        final active = mask & 7 == 1 ? mode : 0;
        final horizontal = mask & 8 != 0;
        final instant = mask & 16 != 0;
        for (final speed in [0, 1, 3, 15, 9999, 0x7fffffff]) {
          final state = mangaPresentation({
            'flags': mode | ((mask & 56) << 1), 'visible': mask & 1 != 0,
            'menu': mask & 2 != 0, 'loading': mask & 4 != 0, 'speed': speed, 'threshold': 150,
          });
          final value = speed.clamp(1, 9999);
          expect(state['mode'], active);
          expect(state['horizontal'], horizontal);
          expect(state['instant'], instant);
          expect(state['snap'], horizontal && !instant && mask & 32 == 0 && mode != 2);
          expect(state['millis'], active == 1 ? value * 1000
              : active == 2 ? f32(f32(16 / value) * 10000).ceil() : 0);
        }
      }
    }
    for (final threshold in [-1, 0, 150, 255, 256]) {
      for (final flags in [0, 4, 8, 12]) {
        final state = mangaPresentation({
          'flags': flags | 384, 'visible': true, 'menu': false, 'loading': false, 'speed': 3, 'threshold': threshold,
        });
        expect(state['filter'], flags >= 8 ? -2 : flags == 0 ? -1 : threshold.clamp(0, 255));
        expect(state['disableScale'], isTrue);
        expect(state['disableClick'], isTrue);
      }
    }
  });

  test('tint matrix uses Android single precision and rejects invalid channels', () {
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
        'flags': 128 | 32 | (horizontal ? 16 : 0), 'speed': 3, 'visible': true, 'menu': false,
        'tail': 'end', 'threshold': 128, 'color': '',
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
      expect(calls.last.method, 'menu');
      await tester.tapAt(const Offset(20, 560));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('第二卷')), const Offset(400, 300));
      await tester.tapAt(const Offset(780, 560));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('第三卷')), const Offset(400, 300));
      await send('rows', [{'id': 3, 'last': true}]);
      expect(find.text('重新加载'), findsOneWidget);
      final first = calls.last.arguments['token'];
      await send('state', {...state, 'revision': 3, 'jump': 2, 'current': 3, 'flags': (state['flags'] as int) | 4});
      expect(calls.where((call) => call.method == 'image'), hasLength(1));
      await tester.tap(find.text('重新加载'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'image');
      expect(calls.last.arguments['token'], isNot(first));
      expect(calls.last.arguments['id'], 3);
    });
  }
}
