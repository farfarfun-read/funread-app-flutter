import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/source_debug.dart';

void main() {
  testWidgets('debug shortcuts and live logs keep links and clear on restart', (tester) async {
    const channel = MethodChannel('funread/sourceDebug');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    const url = 'https://a.example';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff666666, 'secondary': 0xff777777,
          'button': 0x44666666, 'press': 0x44888888, 'text': 0xff111111, 'accent': 0xff337733,
        };
      }
      if (call.method == 'ready') {
        return {'logs': [], 'loading': false, 'help': true, 'keyword': '雪', 'explore': '分类::/a'};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> event(String method, Object? data) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, data)), null);
      await tester.pump();
    }

    await tester.pumpWidget(const MaterialApp(home: SourceDebugScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('雪'));
    await tester.longPress(find.text('分类::/a'));
    await event('explore', '科幻::/b');
    await tester.tap(find.text('科幻::/b'));
    await tester.tap(find.textContaining('++https'));
    await tester.tap(find.textContaining('--https'));
    expect(calls.map((call) => call.arguments), ['keyword', 'choose', 'explore', 'toc', 'content']);
    await event('help', false);
    await event('loading', true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await event('append', {'text': url, 'links': [[0, url.length, url]]});
    await event('loading', false);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tapAt(tester.getTopLeft(find.text(url)) + const Offset(8, 8));
    expect(calls.last.method, 'link');
    expect(calls.last.arguments, url);
    await event('clear', null);
    expect(find.text(url), findsNothing);
  });
}
