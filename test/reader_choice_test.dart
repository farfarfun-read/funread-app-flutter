import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_choice.dart';

void main() {
  testWidgets('style edits keep spaces and cancellation does not submit text', (tester) async {
    const channel = MethodChannel('funread/readerChoice');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'text': 0xff111111, 'background': 0xffeeeeee, 'accent': 0xff0000ff,
          'labels': {'cancel': 'Cancel', 'ok': 'OK'}, 'selected': -2, 'items': [],
          'title': '样式名称', 'initial': '日间', 'hint': 'name', 'message': 'Variable: name, author.',
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 304, height: 190, child: ReaderChoicePanel()))));
    await tester.pumpAndSettle();
    expect(find.text('Variable: name, author.'), findsOneWidget);
    expect(find.text('日间'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' 夜间 ');
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'cancel');
    expect(calls.single.arguments, isNull);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'save');
    expect(calls.last.arguments, ' 夜间 ');
  });

  for (final group in [false, true]) {
    testWidgets('chapter and group names wait for focus and preserve input (group=$group)', (tester) async {
      const channel = MethodChannel('funread/readerChoice');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'text': 0xff111111, 'background': 0xffeeeeee, 'accent': 0xff0000ff,
            'labels': {'cancel': 'Cancel', 'ok': 'OK'}, 'selected': -2,
            'title': '编辑', 'initial': '雪😀', 'cancel': group,
          };
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
        width: 304, height: 150, child: ReaderChoicePanel()))));
      await tester.pumpAndSettle();
      expect(find.text('CANCEL'), group ? findsOneWidget : findsNothing);
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isFalse);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.contentPadding, EdgeInsets.only(top: group ? 12 : 11, bottom: group ? 4 : 1));
      final updated = group ? ' 新组😀 ' : '';
      await tester.enterText(find.byType(TextFormField), updated);
      await tester.tap(find.text('OK'));
      expect(calls.single.method, 'save');
      expect(calls.single.arguments, updated);
      if (!group) {
        field.controller!.text = 'CI New Title 😀';
        await tester.tap(find.text('OK'));
        expect(calls.last.arguments, 'CI New Title 😀');
      }
    });
  }

  testWidgets('charset suggestions match prefixes and allow a custom value', (tester) async {
    const channel = MethodChannel('funread/readerChoice');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'text': 0xff111111, 'background': 0xffeeeeee, 'accent': 0xff0000ff,
          'labels': {'cancel': 'Cancel', 'ok': 'OK'}, 'title': '字符集', 'initial': 'UTF-8',
          'hint': 'charset', 'charsets': ['UTF-8', 'GBK', 'GB2312', 'ASCII'],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ReaderChoicePanel()));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, 'UTF-8');
    await tester.tap(field);
    await tester.enterText(field, 'gb');
    await tester.pumpAndSettle();
    await tester.tap(find.text('GBK').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    expect(calls.single.arguments, 'GBK');
    await tester.enterText(field, ' ISO-8859-1 ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    expect(calls.last.arguments, ' ISO-8859-1 ');
  });

  for (final radio in [false, true]) {
    testWidgets('standalone choice menu exposes five entries and cancel for radio=$radio', (tester) async {
      const channel = MethodChannel('funread/readerChoice');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'text': 0xff111111, 'background': 0xffeeeeee, 'secondary': 0xff555555,
            'accent': 0xff0000ff, 'labels': {'cancel': 'Cancel'}, 'selected': radio ? 1 : -2,
            'title': '选择', 'items': ['一', '二', '三', '四', '五'],
          };
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(
        width: 320, height: radio ? 350 : 302, child: const ReaderChoicePanel()))));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byType(ReaderChoicePanel)).dy;
      expect(tester.getTopLeft(find.byType(ListView)).dy - top, 54);
      expect(tester.getCenter(find.byType(InkWell).first).dy - top, 78);
      expect(find.byIcon(Icons.radio_button_checked), radio ? findsOneWidget : findsNothing);
      expect(find.text('CANCEL'), radio ? findsOneWidget : findsNothing);
      await tester.tap(find.text('五'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'pick');
      expect(calls.single.arguments, 4);
      if (radio) {
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'cancel');
      }
    });
  }
}
