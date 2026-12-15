import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/confirmation.dart';

void main() {
  testWidgets('maintenance shows a title and can decline without authorizing cleanup', (tester) async {
    const channel = MethodChannel('funread/maintenance');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'labels': {'title': '清理缓存', 'ok': '确定', 'cancel': '否'}, 'message': '确定删除？',
          'background': 0xffffffff, 'text': 0xff000000, 'accent': 0xff334455};
      }
      if (call.method != 'height') actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ConfirmationPanel('maintenance')));
    await tester.pumpAndSettle();
    expect(find.text('清理缓存'), findsOneWidget);
    expect(find.text('确定删除？'), findsOneWidget);
    await tester.tap(find.text('否'));
    await tester.tap(find.text('确定'));
    expect(actions, ['cancel']);
  });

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
      await tester.pumpWidget(const MaterialApp(home: ConfirmationPanel('openUrl')));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(height, greaterThan(600));
      expect(tester.widget<Text>(find.text(message)).style?.height, 22 / 16);
      expect(tester.getSize(find.text(labels[action]!)).height, 19);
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
