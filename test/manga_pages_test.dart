import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/manga_pages.dart';
import 'package:funread_app_flutter/manga_status.dart';

void main() {
  test('manga preload reuses active requests and drops old responses within the byte limit', () async {
    final calls = <int, Completer<Uint8List>>{};
    final cancelled = <int>[], adopted = <int>[];
    final cache = MangaPreloader((id, token) {
      expect(token, -id);
      return (calls[id] = Completer<Uint8List>()).future;
    }, cancelled.add, 3);
    cache.plan([4, 5, 6]);
    expect(calls.keys, [4]);
    calls[4]!.complete(Uint8List(3));
    await Future<void>.delayed(Duration.zero);
    expect(calls.keys, [4]);
    expect(await cache.take(4, adopted.add), hasLength(3));
    expect(calls.keys, [4, 5]);
    final visible = cache.take(5, adopted.add);
    expect(adopted, [-5]);
    expect(calls.keys, [4, 5, 6]);
    cache.plan([3, 2]);
    expect(cancelled, [-6]);
    calls[5]!.complete(Uint8List(1));
    calls[6]!.complete(Uint8List(2));
    expect(await visible, hasLength(1));
    await Future<void>.delayed(Duration.zero);
    expect(cache.take(6, adopted.add), isNull);
    calls[3]!.completeError(const FormatException('offline'));
    await Future<void>.delayed(Duration.zero);
    expect(calls.keys, [4, 5, 6, 3, 2]);
    calls[2]!.complete(Uint8List(4));
    await Future<void>.delayed(Duration.zero);
    expect(cache.take(2, adopted.add), isNull);
    expect(cache.take(3, adopted.add), isNull);
    cache.plan([1]);
    cache.plan([]);
    expect(cancelled, [-6, -1]);
    calls[1]!.complete(Uint8List(1));
  });

  const channel = MethodChannel('funread/mangaStatus');
  const codec = StandardMethodCodec();
  const volumes = [
    {'first': 1, 'count': 0, 'kind': 2, 'title': '第一卷'},
    {'first': 2, 'count': 0, 'kind': 2, 'title': '第二卷'},
    {'first': 3, 'count': 0, 'kind': 2, 'title': '第三卷'},
  ];

  test('comic rows use the visible chapter ranges and stable IDs across prepends', () {
    final rows = MangaRows([
      volumes.first,
      {'first': 60, 'count': 2, 'kind': 1, 'title': '序章'},
      {'first': 10, 'count': 3, 'kind': 0, 'title': '正文'},
    ]);
    expect(rows.length, 8);
    expect(rows[0], {'id': 1, 'message': '第一卷', 'volume': true});
    expect(rows[1], {'id': 60, 'message': '阅读 序章', 'volume': false});
    expect(rows[2], {'id': 61, 'last': false});
    expect(rows[3], {'id': 62, 'last': true});
    expect(rows[4], {'id': 63, 'message': '已读完 序章', 'volume': false});
    expect(rows[5], {'id': 10, 'last': false});
    expect(rows[7], {'id': 12, 'last': true});
    for (var i = 0; i < rows.length; i++) {
      expect(rows.indexOf(rows[i]['id']), i);
    }
    expect(rows.indexOf(59), -1);
    expect(rows.indexOf(13), -1);
    expect(() => rows[-1], throwsRangeError);
    expect(() => rows[8], throwsRangeError);
  });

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
      final calls = <MethodCall>[];
      final state = <String, Object>{
        'revision': 1, 'loading': false, 'hidden': true, 'current': 2, 'jump': 1,
        'flags': 128 | 32 | (horizontal ? 16 : 0), 'speed': 3, 'visible': true, 'menu': false,
        'tail': 'end', 'threshold': 128, 'color': '',
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'chapters': volumes.sublist(1), 'state': state, 'background': 0xff141414};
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
      await send('chapters', volumes);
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
      await send('chapters', [{'first': 3, 'count': 1, 'kind': 0, 'title': '第三卷'}]);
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
