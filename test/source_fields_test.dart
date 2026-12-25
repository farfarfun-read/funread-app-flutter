import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_form.dart';
import 'package:funread_app_flutter/source_fields.dart';

void main() {
  testWidgets('code preview is selectable and only an editable import can submit JSON', (tester) async {
    const channel = MethodChannel('funread/codeEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const source = '{"name":"雪😀"}';
    var editable = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'text': 0xff111111, 'accent': 0xff444444,
          'syntax': [['name', 'json', 0xff0000ff]], 'code': source,
          'labels': {'save': '保存'}, if (editable) 'save': pixel,
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: CodeEditorPanel()));
    await tester.pumpAndSettle();
    expect(find.text('code view'), findsOneWidget);
    final field = find.byType(TextField);
    final input = tester.widget<TextField>(field);
    expect(input.readOnly, isTrue);
    expect(input.enableInteractiveSelection, isTrue);
    expect(find.byTooltip('保存'), findsNothing);
    final text = input.controller!.buildTextSpan(context: tester.element(field), withComposing: false);
    expect(text.toPlainText(), source);
    expect(text.children![1].style!.color, const Color(0xff0000ff));
    editable = true;
    await tester.pumpWidget(const MaterialApp(home: CodeEditorPanel(key: ValueKey('edit'))));
    for (var i = 0; i < 100 && find.byTooltip('保存').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('code edit'), findsOneWidget);
    const changed = '{\n  "name": "风"\n}';
    await tester.enterText(field, changed);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'save');
    expect(calls.single.arguments, changed);
  });

  testWidgets('variable editor keeps raw text, clears and discards without saving', (tester) async {
    await tester.binding.setSurfaceSize(const Size(288, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('funread/variableEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'card': 0xffffffff, 'background': 0xffeeeeee, 'primary': 0xff000000, 'text': 0xff111111,
          'accent': 0xff444444, 'secondary': 0xff888888, 'title': '设置变量', 'variable': '旧值',
          'comment': '说明\nsource.getVariable()', 'labels': {'save': '保存', 'comment': '变量说明'}, 'save': pixel,
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final value in [' 变更\n雪😀 ', '', null]) {
      calls.clear();
      await tester.pumpWidget(MaterialApp(home: ReaderForm.variable(key: ValueKey(value))));
      for (var i = 0; i < 100 && find.byTooltip('保存').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text('旧值'), findsOneWidget);
      expect(tester.getTopLeft(find.text('变量说明')).dy -
          tester.getBottomLeft(find.byType(TextFormField)).dy, 11);
      expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '说明\nsource.getVariable()');
      if (value == '') {
        tester.widget<EditableText>(find.byType(EditableText).first).controller.clear();
        await tester.pump();
      } else {
        await tester.enterText(find.byType(TextFormField), value ?? '丢弃');
      }
      if (value == null) {
        await tester.tapAt(const Offset(8, 8));
      } else {
        await tester.tap(find.byTooltip('保存'));
      }
      await tester.pumpAndSettle();
      expect(calls.single.method, value == null ? 'cancel' : 'save');
      expect(calls.single.arguments, value);
    }
  });

  testWidgets('HTTP TTS fields limit JSON and JS syntax and leave names plain', (tester) async {
    final heights = <int>[];
    const channel = MethodChannel('funread/sourceFields');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'card': 0xffffffff, 'background': 0xffeeeeee, 'primary': 0xff000000, 'text': 0xff111111,
          'accent': 0xff444444, 'secondary': 0xff888888, 'maxLines': 2147483647,
          'syntax': [['var', 'js', 0xff0000ff], ['title', 'json', 0xff00ff00]],
          'fieldSyntax': {'name': 'plain', 'loginUi': 'json', 'loginCheckJs': 'js'},
        };
      }
      if (call.method == 'ready') {
        return {'revision': 1, 'fields': [
          for (final key in ['name', 'url', 'loginUi', 'loginCheckJs'])
            {'key': key, 'hint': key, 'value': 'var title'},
        ]};
      }
      if (call.method == 'height') heights.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SourceFieldsPanel()));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final colors = <List<Color?>>[];
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.maxLines, isNull);
      final span = field.controller!.buildTextSpan(context: tester.element(fields.first), withComposing: false);
      expect(span.toPlainText(), 'var title');
      colors.add([for (final part in span.children ?? <InlineSpan>[])
        if (part.style?.color != null) part.style!.color]);
    }
    const js = Color(0xff0000ff), json = Color(0xff00ff00);
    expect(colors, [[], [js, json], [json], [js]]);
    final initial = heights.last;
    expect(initial, lessThan(600));
    await tester.enterText(fields.first, 'a\nb\nc');
    await tester.pumpAndSettle();
    expect(heights.last, greaterThan(initial));
  });

  testWidgets('source code fields keep selected UTF-16 ranges and isolate tab edits', (tester) async {
    const channel = MethodChannel('funread/sourceFields');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'text': 0xff111111, 'accent': 0xff444444,
          'secondary': 0xff888888, 'maxLines': 10, 'syntax': [
            ['@js:', 0xff00ff00], ['var', 0xff0000ff],
          ],
        };
      }
      if (call.method == 'ready') {
        return {'revision': 1, 'fields': [
          {'hint': 'Name', 'value': '@js:var 😃'},
          {'hint': 'Enable JS', 'value': false},
        ]};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> send(String method, Object value) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)), (_) {});
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const MaterialApp(home: SourceFieldsPanel()));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final input = tester.widget<TextField>(field);
    expect(input.maxLines, 10);
    expect(input.style!.fontSize, 18);
    expect(input.decoration!.labelStyle!.color, const Color(0xff444444));
    expect(input.decoration!.floatingLabelStyle!.color, const Color(0xff444444));
    final controller = input.controller!;
    final span = controller.buildTextSpan(context: tester.element(field), withComposing: false);
    expect(span.toPlainText(), '@js:var 😃');
    expect(span.children![1].style!.color, const Color(0xff0000ff));
    await tester.showKeyboard(field);
    expect(calls.last.method, 'focus');
    controller.selection = const TextSelection(baseOffset: 10, extentOffset: 8);
    await send('insert', '雪');
    expect(calls.last.arguments, {'revision': 1, 'index': 0, 'value': '@js:var 雪'});
    await tester.tap(find.text('Enable JS'));
    expect(calls.last.arguments, {'revision': 1, 'index': 1, 'value': 'true'});
    await send('fields', {'revision': 2, 'fields': [{'hint': 'Title', 'value': 'Title selector'}]});
    expect(find.text('Enable JS'), findsNothing);
    await send('fields', {'revision': 1, 'fields': []});
    await send('insert', 'ignored');
    expect(tester.widget<TextField>(field).controller!.text, 'Title selector');
    await tester.enterText(field, 'h1@text');
    expect(calls.last.arguments, {'revision': 2, 'index': 0, 'value': 'h1@text'});
  });

  test('source indentation is added only inside existing text', () {
    String enter(String text, int at) {
      final old = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: at));
      final next = TextEditingValue(text: text.replaceRange(at, at, '\n'),
        selection: TextSelection.collapsed(offset: at + 1));
      return const SourceIndent().formatEditUpdate(old, next).text;
    }
    expect(enter('a\n  if(x){z', 10), 'a\n  if(x){\n  \tz');
    expect(enter('a\n// test!', 9), 'a\n// test\n//!');
    expect(enter('abc(', 4), 'abc(\n');
    expect(enter('(a)', 2), '(a\n\t)');
  });
}
