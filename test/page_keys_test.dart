import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/page_keys.dart';

void main() {
  testWidgets('hardware keys append to the active field and reset waits for OK', (tester) async {
    const channel = MethodChannel('funread/pageKeys');
    final messenger = tester.binding.defaultBinaryMessenger;
    final saves = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'titleColor': 0x8a000000, 'prev': '24,', 'next': '25', 'text': 0xff121212, 'accent': 0xff009688,
          'button': 0xffcccccc, 'secondary': 0xff999999, 'background': 0xffffffff,
          'labels': {'title': '自定义', 'prev': '上一页', 'next': '下一页',
            'help': '说明', 'reset': '重置', 'ok': '确定'},
        };
      }
      if (call.method == 'save') saves.add(call.arguments);
      return null;
    });
    Future<void> key(int code) async {
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('key', code)), (_) {});
      await tester.pump();
    }

    await tester.pumpWidget(const MaterialApp(home: PageKeysPanel()));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('自定义')).style!.color, const Color(0x8a000000));
    final fields = find.byType(TextField);
    await tester.tap(fields.first);
    await tester.pump();
    await key(24);
    expect(find.text('24,24'), findsOneWidget);
    await tester.tap(fields.last);
    await tester.pump();
    await key(93);
    expect(find.text('25,93'), findsOneWidget);
    await tester.tap(find.text('重置'));
    await tester.pump();
    expect(saves, isEmpty);
    await tester.enterText(fields.first, ' 23,24,024');
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(saves.single, {'prev': ' 23,24,024', 'next': ''});
  });
}
