import 'package:funread_app_flutter/reader_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/change_cover.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('three covers per row keep the native aspect and select the refreshed candidate', (tester) async {
    const channel = MethodChannel('funread/changeCover');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final previews = <Map>[];
    final rows = [
      for (var i = 0; i < 4; i++) {
        'url': 'book$i', 'cover': i == 0 ? 'use_default_cover' : 'cover$i',
        'source': 'Source $i', 'origin': 'origin$i', 'name': '雪', 'author': '林',
      },
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'artwork') return coverFixture();
      if (call.method == 'config') {
        final pixel = coverFixture()['image'];
        return {
          'accent': 0xff333333, 'background': 0xffffffff, 'text': 0xff111111, 'primary': 0xff000000,
          'stop': pixel, 'refresh': pixel,
          'labels': {'cover': '封面', 'stop': '停止', 'refresh': '刷新', 'title': '更换封面'},
        };
      }
      if (call.method == 'preview') {
        previews.add(call.arguments);
        return null;
      }
      if (call.method == 'ready') return {'rows': rows, 'loading': false};
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final covers = find.byType(ReaderCover);
    Future<void> showGrid(double width, double density) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(devicePixelRatio: density),
        child: Center(child: SizedBox(width: width, height: 420, child: const ChangeCoverGrid())),
      )));
      await tester.pumpAndSettle();
    }
    await showGrid(288, 1);
    expect(tester.getSize(covers.first), const Size(72, 100));
    expect(tester.getTopLeft(covers.at(3)).dy - tester.getTopLeft(covers.first).dy, 152);
    expect(previews.map((row) => row['key']), ['book1', 'book2', 'book3']);
    expect(previews.first['origin'], 'origin1');
    expect(previews.first['cover'], 'cover1');
    await showGrid(288, 2);
    expect(tester.getSize(covers.first), const Size(72, 100.5));
    await showGrid(312, 1);
    expect(covers, findsNWidgets(4));
    expect(tester.getSize(covers.first), const Size(80, 112));
    expect(tester.getTopLeft(covers.at(3)).dx, tester.getTopLeft(covers.first).dx);
    await tester.tap(covers.first, warnIfMissed: false);
    expect(calls.single.arguments, {'url': 'book0', 'origin': 'origin0', 'cover': 'use_default_cover'});
    await tester.tap(find.byTooltip('刷新'));
    expect(calls.last.arguments, false);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      MethodCall('update', {'rows': rows, 'loading': true})), null);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('停止'));
    expect(calls.last.method, 'toggle');
    expect(calls.last.arguments, true);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      MethodCall('update', {'loading': false, 'rows': [rows.first, rows.last, rows[1]]})), null);
    await tester.pumpAndSettle();
    expect(find.text('Source 2'), findsNothing);
    await tester.tap(find.text('Source 3'));
    expect(calls.last.method, 'select');
    expect(calls.last.arguments, {'url': 'book3', 'origin': 'origin3', 'cover': 'cover3'});
  });
}
