import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_form.dart';
import 'package:funread_app_flutter/source_fields.dart';

void main() {
  testWidgets('code preview is selectable and only an editable import can submit JSON', (tester) async {
    const source = '{"name":"雪😀"}';
    await tester.pumpWidget(const MaterialApp(home: CodeEditorPanel(code: source)));
    final field = find.byType(TextField);
    final input = tester.widget<TextField>(field);
    expect(input.readOnly, isTrue);
    expect(input.enableInteractiveSelection, isTrue);
    expect(find.byTooltip('保存'), findsNothing);
    final text = input.controller!.buildTextSpan(context: tester.element(field), withComposing: false);
    expect(text.toPlainText(), source);
    expect(text.children![1].style!.color, const Color(0xffb162a0));
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: CodeEditorPanel(
          key: const ValueKey('edit'),
          code: source,
          save: (value) async {
            result = value;
          },
        ),
      ),
    );
    const changed = '{\n  "name": "风"\n}';
    await tester.enterText(field, changed);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(result, changed);
  });

  testWidgets('variable editor keeps raw text, clears and discards without saving', (tester) async {
    await tester.binding.setSurfaceSize(const Size(288, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('funread/variableEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'card': 0xffffffff,
          'background': 0xffeeeeee,
          'primary': 0xff000000,
          'text': 0xff111111,
          'accent': 0xff444444,
          'secondary': 0xff888888,
          'title': '设置变量',
          'variable': '旧值',
          'comment': '说明\nsource.getVariable()',
          'labels': {'save': '保存', 'comment': '变量说明'},
          'save': pixel,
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
      expect(tester.getTopLeft(find.text('变量说明')).dy - tester.getBottomLeft(find.byType(TextFormField)).dy, 11);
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

  testWidgets('speech fields preserve raw snippets, distinguish headers and JS and submit multiline changes', (
    tester,
  ) async {
    Map? draft;
    await tester.pumpWidget(
      MaterialApp(
        home: SourceFieldsPanel(
          original: const {'name': 'var', 'jsLib': 'var a', 'header': '{"key":"var"}'},
          rss: false,
          speech: true,
          save: (row) async {
            draft = row;
          },
        ),
      ),
    );
    for (final entry in {'name': false, 'header': true, 'jsLib': true}.entries) {
      final node = find.byKey(ValueKey((0, entry.key)));
      final field = tester.widget<TextField>(node);
      expect(field.maxLines, isNull);
      final span = field.controller!.buildTextSpan(context: tester.element(node), withComposing: false);
      expect(span.children?.isNotEmpty ?? false, entry.value);
    }
    await tester.enterText(find.byKey(const ValueKey((0, 'jsLib'))), 'a\nb\nc');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(draft!['jsLib'], 'a\nb\nc');
  });

  for (final rss in [false, true]) {
    testWidgets('edits and switches stay on their own tabs rss=$rss', (tester) async {
      Map? saved, debug;
      final row = rss
          ? {'sourceName': '源', 'sourceUrl': 'https://example.org', 'ruleTitle': 'title', 'enableJs': 1}
          : {
              'bookSourceName': '源',
              'bookSourceUrl': 'https://example.org',
              'ruleSearch': '{"name":"title","hidden":"keep"}',
              'ruleExplore': '{"name":"other"}',
            };
      await tester.pumpWidget(
        MaterialApp(
          home: SourceFieldsPanel(
            original: row,
            rss: rss,
            save: (draft) async {
              saved = draft;
            },
            debug: (draft) async {
              debug = draft;
            },
          ),
        ),
      );
      expect(find.byType(DropdownButton<int>), rss ? findsNothing : findsOneWidget);
      await tester.tap(find.text('Cookie'));
      await tester.tap(find.text(rss ? '列表' : '搜索'));
      await tester.pumpAndSettle();
      final input = find.byKey(ValueKey((1, rss ? 'ruleTitle' : 'name')));
      expect(tester.widget<TextField>(input).controller!.text, 'title');
      await tester.enterText(input, 'h1@text');
      await tester.tap(find.text(rss ? '正文' : '发现'));
      await tester.pumpAndSettle();
      if (rss) {
        await tester.tap(find.text('允许脚本'));
      } else {
        expect(tester.widget<TextField>(find.byKey(const ValueKey((2, 'name')))).controller!.text, 'other');
      }
      await tester.tap(find.byTooltip('调试'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(saved, debug);
      expect(saved!['enabledCookieJar'], false);
      if (rss) {
        expect(saved!['enableJs'], false);
        expect(saved!['ruleTitle'], 'h1@text');
      } else {
        expect(saved!['ruleSearch'], {'name': 'h1@text', 'hidden': 'keep'});
        expect(saved!['ruleExplore']['name'], 'other');
      }
    });
  }

  testWidgets('auxiliary key replaces the selected UTF-16 range', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        home: SourceFieldsPanel(
          original: const {'sourceName': '@js:var 😃'},
          rss: true,
          keys: Future.value([
            {'key': '雪', 'value': '雪'},
          ]),
          save: (_) async {},
        ),
      ),
    );
    final node = find.byType(TextField).first;
    await tester.tap(node);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(node).controller!;
    input.selection = const TextSelection(baseOffset: 8, extentOffset: 10);
    await tester.tap(find.text('雪'));
    await tester.pump();
    expect(input.text, '@js:var 雪');
  });

  test('source indentation is added only inside existing text', () {
    String enter(String text, int at) {
      final old = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: at),
      );
      final next = TextEditingValue(
        text: text.replaceRange(at, at, '\n'),
        selection: TextSelection.collapsed(offset: at + 1),
      );
      return const SourceIndent().formatEditUpdate(old, next).text;
    }

    expect(enter('a\n  if(x){z', 10), 'a\n  if(x){\n  \tz');
    expect(enter('a\n// test!', 9), 'a\n// test\n//!');
    expect(enter('abc(', 4), 'abc(\n');
    expect(enter('(a)', 2), '(a\n\t)');
  });
}
