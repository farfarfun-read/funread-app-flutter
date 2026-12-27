import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/replace_edit.dart';

import 'cover_fixture.dart';
import 'store.dart';

void main() {
  testWidgets('replacement draft, keyboard toolbar and pasted fields', (tester) async {
    const channel = MethodChannel('funread/replaceEdit');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    const id = -9007199254740993;
    const target = {'session': 1, 'id': id};
    const draft = {
      'id': id, 'name': 'Rule', 'group': 'A', 'pattern': 'abcd', 'replacement': 'after',
      'scope': '雪', 'excludeScope': '雨', 'timeoutMillisecond': 3000, 'isRegex': true, 'scopeTitle': false,
      'scopeContent': true, 'isEnabled': false, 'order': -11,
    };
    final store = testStore('replace_rules', [
      [id, 'Rule', 'A', 'abcd', 'after', '雪', false, true, '雨', false, true, 3000, -11],
    ]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444, 'text': 0xff111111,
          'labels': {for (final key in ['name', 'group', 'pattern', 'replacement', 'scope', 'exclude', 'timeout', 'title',
            'content', 'regex', 'help', 'save', 'editor', 'copy', 'paste', 'more']) key: key},
          'help': coverFixture()['image'], 'saveIcon': coverFixture()['image'],
        };
      }
      if (call.method == 'ready') return target;
      if (call.method == 'store') return store;
      if (call.method == 'paste') {
        calls.add(call);
        return jsonEncode({...draft, 'id': 2, 'order': 2, 'isEnabled': true, 'isRegex': false, 'name': 'Pasted'});
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> send(String method, Object data) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, data)), (result) {
          if (result != null) channel.codec.decodeEnvelope(result);
        });
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MaterialApp(home: ReplaceEditPanel()));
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
    await send('keys', testStore('keyboardAssists', [[0, '插入', '雪😀', 0], [1, '隐藏', 'x', 1]]));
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
    expect(calls.last.method, 'copy');
    expect(jsonDecode(calls.last.arguments), {...draft, 'pattern': 'a雪😀d', 'scopeTitle': true});
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('paste'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'paste');
    await waitForRows(tester, 'Pasted', 1);
    await send('open', {'session': 0, 'pattern': 'stale'});
    expect(find.text('Pasted'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '9a00');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'save');
    expect(calls.last.arguments['session'], 1);
    expect(jsonDecode(calls.last.arguments['base']), draft);
    expect(jsonDecode(calls.last.arguments['draft']),
        {...draft, 'isRegex': false, 'name': 'Pasted', 'timeoutMillisecond': 900});
    await send('open', {'session': 2, 'pattern': 'fresh', 'isRegex': false});
    expect(find.text('fresh'), findsNWidgets(2));
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments.containsKey('base'), isFalse);
    expect(jsonDecode(calls.last.arguments['draft'])['isRegex'], false);
  });
}
