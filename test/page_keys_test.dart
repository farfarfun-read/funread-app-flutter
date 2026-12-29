import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/page_keys.dart';

void main() {
  testWidgets('翻页按键按焦点追加，用半角逗号分隔，重置后仍需确认', (tester) async {
    final saves = <Map>[];
    await tester.pumpWidget(MaterialApp(home: PageKeysPanel(config: const {
      'prev': '24,', 'next': '25', 'text': 0xff121212, 'accent': 0xff009688,
      'button': 0xffcccccc, 'secondary': 0xff999999, 'background': 0xffffffff,
      'labels': {'title': '自定义', 'prev': '上一页', 'next': '下一页',
        'help': '说明', 'reset': '重置', 'ok': '确认'},
    }, onSave: saves.add)));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.tap(fields.first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(tester.widget<TextField>(fields.first).controller!.text, '24,29');
    await tester.tap(fields.last);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    expect(tester.widget<TextField>(fields.last).controller!.text, '25,30');
    await tester.tap(find.text('重置'));
    await tester.pump();
    expect(saves, isEmpty);
    await tester.enterText(fields.first, ' 23,24,024,4,111,67');
    await tester.tap(find.text('确认'));
    await tester.pump();
    expect(saves.single, {'prevKeyCodes': '23,24', 'nextKeyCodes': ''});
  });
}
