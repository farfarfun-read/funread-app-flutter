import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/rss_history.dart';

void main() {
  testWidgets('RSS history opens only recognized links and waits for confirmed deletion', (tester) async {
    const channel = MethodChannel('funread/rssHistory');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    const url = 'https://example.invalid';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff000000, 'accent': 0xff336699, 'background': 0xffffffff, 'secondary': 0xff333333,
          'labels': {'title': '阅读记录', 'clear': 'Clear'},
        };
      }
      if (call.method == 'rows') {
        return [
          {'title': '今天', 'record': '😀$url 备注', 'links': [[2, 2 + url.length]]},
          {'title': '', 'record': 'offline', 'links': []},
        ];
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: RssHistoryPanel()));
    await tester.pumpAndSettle();
    expect(calls.singleWhere((c) => c.method == 'height').arguments, 156);
    expect(tester.getTopLeft(find.text('今天')).dy, lessThan(tester.getTopLeft(find.text('offline')).dy));
    await tester.tap(find.text('offline'));
    await tester.tap(find.text(url));
    expect(calls.where((c) => c.method == 'open').single.arguments, {'index': 0, 'link': 0});
    await tester.tap(find.text('CLEAR'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'clear');
    expect(find.text('offline'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(const MethodCall('cleared')), null);
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsNothing);
    expect(calls.last.arguments, kToolbarHeight.toInt());
  });
}
