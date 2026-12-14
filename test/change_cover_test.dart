import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/change_cover.dart';

void main() {
  testWidgets('three covers per row keep the native aspect and select the refreshed candidate', (tester) async {
    const channel = MethodChannel('funread/changeCover');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final rows = [
      for (var i = 0; i < 4; i++) {
        'url': 'book$i', 'cover': i == 0 ? 'use_default_cover' : 'cover$i',
        'source': 'Source $i', 'origin': 'origin$i', 'name': '雪', 'author': '林',
      },
    ];
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') return call.arguments['id'];
      if (call.method == 'resize') return call.arguments;
      return null;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'text': 0xff111111, 'primary': 0xff000000, 'labels': {'cover': '封面'}};
      }
      if (call.method == 'ready') return rows;
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 312, height: 420, child: ChangeCoverGrid()))));
    await tester.pumpAndSettle();
    final covers = find.byType(AndroidView);
    expect(covers, findsNWidgets(4));
    expect(tester.getSize(covers.first), const Size(80, 112));
    expect(tester.getTopLeft(covers.at(3)).dx, tester.getTopLeft(covers.first).dx);
    await tester.tap(covers.first, warnIfMissed: false);
    expect(calls.single.arguments, {'url': 'book0', 'cover': 'use_default_cover'});
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      MethodCall('rows', [rows.first, rows.last, rows[1]])), null);
    await tester.pumpAndSettle();
    expect(find.text('Source 2'), findsNothing);
    await tester.tap(find.text('Source 3'));
    expect(calls.last.method, 'select');
    expect(calls.last.arguments, {'url': 'book3', 'cover': 'cover3'});
  });
}
