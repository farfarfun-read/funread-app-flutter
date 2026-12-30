import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/page_keys.dart';

void main() {
  testWidgets('窄屏录入 PAGE_DOWN 保持输入框位置，退格删除，重置确认后清空两个按键', (tester) async {
    final saves = <Map>[];
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: Center(
      child: SizedBox(width: 256, child: PageKeysPanel(config: const {
        'prev': '', 'next': '', 'text': 0xff212121, 'accent': 0xff105ffa,
        'button': 0x63acacac, 'secondary': 0xff737373, 'background': 0xfff6f7fb,
        'labels': {'title': '自定义翻页按键', 'prev': '上一页按键', 'next': '下一页按键',
          'help': '将焦点放到输入框按下物理按键会自动录入键值，多个按键会自动用英文逗号隔开。', 'reset': '重置', 'ok': '确认'},
      }, onSave: saves.add)),
    )));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final bounds = tester.getRect(fields.last);
    expect(bounds.left, 57);
    expect(bounds.right, 263);
    await tester.tap(fields.last);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    final active = tester.widget<TextField>(fields.last);
    expect(active.decoration!.focusedBorder!.borderSide.width, 2);
    expect(tester.getTopLeft(find.text('下一页按键')).dy, closeTo(bounds.top, 1));
    final controller = active.controller!;
    expect(controller.text, '93');
    expect(tester.widget<TextField>(fields.first).controller!.text, isEmpty);
    expect(tester.getRect(fields.last), bounds);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(controller.text, '9');
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(saves, isEmpty);
    await tester.tap(find.text('确认'));
    expect(saves.single, {'prevKeyCodes': '', 'nextKeyCodes': ''});
  });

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
