import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/replace_edit.dart';

import 'package:funread_app_flutter/api.dart';
import 'store.dart';

void main() {
  testWidgets('replacement draft, keyboard toolbar and pasted fields', (tester) async {
    const channel = SystemChannels.platform;
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    const id = -9007199254740993;
    const draft = {
      'id': id,
      'name': 'Rule',
      'group': 'A',
      'pattern': 'abcd',
      'replacement': 'after',
      'scope': '雪',
      'excludeScope': '雨',
      'timeoutMillisecond': 3000,
      'isRegex': true,
      'scopeTitle': false,
      'scopeContent': true,
      'isEnabled': false,
      'order': -11,
    };
    final store = testStore('replace_rules', [
      [id, 'Rule', 'A', 'abcd', 'after', '雪', false, true, '雨', false, true, 3000, -11],
    ]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'Clipboard.getData') {
        calls.add(call);
        return {
          'text': jsonEncode({
            ...draft,
            'id': 2,
            'order': 2,
            'isEnabled': true,
            'isRegex': false,
            'name': 'Pasted',
          }),
        };
      }
      if (call.method == 'Clipboard.setData') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final keys = testStore('keyboardAssists', [
      [0, '插入', '雪😀', 0],
      [1, '隐藏', 'x', 1],
    ]);
    final original = storedReplacement((store, id));
    expect(original, draft);
    Widget panel({Map? row}) => MaterialApp(
      home: ReplaceEditPanel(
        key: UniqueKey(),
        base: row,
        pattern: 'fresh',
        regex: false,
        keys: Future.value(storedRows((keys, 'keyboardAssists')).where((row) => row['type'] == 0).toList()),
        config: {
          'background': 0xffffffff,
          'primary': 0xff000000,
          'accent': 0xff444444,
          'text': 0xff111111,
          'labels': {
            for (final key in [
              'name',
              'group',
              'pattern',
              'replacement',
              'scope',
              'exclude',
              'timeout',
              'title',
              'content',
              'regex',
              'help',
              'save',
              'editor',
              'copy',
              'paste',
              'more',
            ])
              key: key,
          },
        },
        help: (keyboard) => calls.add(MethodCall(keyboard ? 'keyboardHelp' : 'help')),
        onSave: (base, draft) async {
          calls.add(MethodCall('save', {'base': base, 'draft': draft}));
        },
      ),
    );

    await tester.pumpWidget(panel(row: original));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Rule', 1);
    expect(find.byType(TextField), findsNWidgets(7));
    await tester.tap(find.byTooltip('help'));
    expect(calls.last.method, 'help');
    await tester.tap(find.text('title'));
    final pattern = find.byType(TextField).at(2);
    await tester.showKeyboard(pattern);
    final controller = tester.widget<TextField>(pattern).controller!;
    controller.selection = const TextSelection(baseOffset: 3, extentOffset: 1);
    expect(find.text('插入'), findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && find.text('插入').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('隐藏'), findsNothing);
    await tester.tap(find.text('插入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('❓'));
    expect(calls.last.method, 'keyboardHelp');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(controller.text, 'a雪😀d');
    expect(controller.selection.baseOffset, 4);
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('copy'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'Clipboard.setData');
    expect(jsonDecode(calls.last.arguments['text']), {...draft, 'pattern': 'a雪😀d', 'scopeTitle': true});
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('paste'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'Clipboard.getData');
    await waitForRows(tester, 'Pasted', 1);
    await tester.pumpAndSettle();
    expect(find.text('Pasted'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '9a00');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'save');
    expect(calls.last.arguments['base'], draft);
    expect(calls.last.arguments['draft'], {
      ...draft,
      'isRegex': false,
      'name': 'Pasted',
      'timeoutMillisecond': 900,
    });
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    expect(find.text('fresh'), findsNWidgets(2));
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments['base'], isNull);
    expect(calls.last.arguments['draft']['isRegex'], false);
  });
}
