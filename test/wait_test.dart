import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/wait.dart';

void main() {
  testWidgets('progress message wraps and the dialog shrinks when the count changes', (tester) async {
    const channel = MethodChannel('funread/wait');
    final messenger = tester.binding.defaultBinaryMessenger;
    final heights = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'message': '加载中', 'background': 0xff202020, 'text': 0xffffffff, 'accent': 0xff224466};
      }
      if (call.method == 'height') heights.add(call.arguments as int);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(width: 220, height: 70, child: WaitPanel()))));
    await tester.pump();
    expect(find.text('加载中'), findsOneWidget);
    final spinner = find.byType(CircularProgressIndicator);
    expect(tester.getSize(spinner), const Size.square(20));
    expect(tester.widget<CircularProgressIndicator>(spinner).color, const Color(0xff224466));
    final initial = heights.single;
    expect(initial, 74);
    for (final message in ['添加中... (1)\n长书名 雪😀\n正在更新目录', '2']) {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('message', message)), null);
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      expect(find.text('加载中'), findsNothing);
    }
    expect(heights[1], greaterThan(initial));
    expect(heights.last, initial);
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: true), child: WaitPanel())));
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(tester.getSize(find.byIcon(Icons.refresh)), const Size.square(30));
    expect(heights.last, initial);
  });
}
