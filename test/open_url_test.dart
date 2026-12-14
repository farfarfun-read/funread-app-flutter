import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/open_url.dart';

void main() {
  for (final action in ['cancel', 'ok']) {
    testWidgets('show complete URL and send $action exactly once', (tester) async {
      const channel = MethodChannel('funread/openUrl');
      const labels = {'cancel': '取消', 'ok': '确定'};
      final actions = <String>[];
      final message = '来源😀 正在请求跳转链接/应用，是否跳转？\n\nhttps://ci.invalid/?q=雪&x=+${'x' * 4000}#end';
      var height = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'labels': labels, 'message': message, 'background': 0xffffffff,
            'text': 0xff000000, 'accent': 0xff334455};
        }
        if (call.method == 'height') {
          height = call.arguments;
        } else {
          actions.add(call.method);
        }
        return null;
      });
      await tester.pumpWidget(const MaterialApp(home: OpenUrlPanel()));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(height, greaterThan(600));
      final button = find.text(labels[action]!);
      final before = tester.getCenter(button);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(button), before);
      expect(actions, isEmpty);
      await tester.tap(button);
      await tester.tap(button);
      await tester.tap(find.text(labels[action == 'ok' ? 'cancel' : 'ok']!));
      expect(actions, [action]);
    });
  }
}
