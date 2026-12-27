import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/rule_edit.dart';
import 'package:funread_app_flutter/api.dart';

import 'store.dart';

Future<void> waitForFields(WidgetTester tester, String text) async {
  for (var i = 0; i < 100 && find.text(text).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('server editor masks credentials and preserves the draft on write failure', (tester) async {
    final row = {'name': 'CI', 'url': 'https://ci.invalid', 'username': '雪', 'password': ' test '};
    final saves = <Map>[];
    await tester.pumpWidget(
      MaterialApp(
        home: RuleEditPanel(
          config: {
            'background': 0xffffffff,
            'primary': 0xff000000,
            'accent': 0xff444444,
            'card': 0xffffffff,
            'text': 0xff111111,
            'serverType': 'WEBDAV',
            'labels': {
              for (final key in ['title', 'name', 'save', 'cancel']) key: key,
            },
          },
          base: row,
          cancel: () {},
          save: (value) async {
            saves.add(value);
            return saves.length > 1;
          },
        ),
      ),
    );

    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.enterText(fields.first, ' 书架 ');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('save'));
      await tester.pumpAndSettle();
      expect(saves[i], {...row, 'name': ' 书架 '});
    }
  });

  testWidgets('TXT rule validation keeps the draft open for correction', (tester) async {
    final saves = <Map>[];
    final store = testStore('txtTocRules', [
      [-8, '雪', '[', 'Part 1', -9, false],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: RuleEditPanel(
          config: {
            'background': 0xffffffff,
            'primary': 0xff000000,
            'accent': 0xff444444,
            'card': 0xffffffff,
            'text': 0xff111111,
            'editing': true,
            'original': '-8',
            'labels': {
              for (final key in ['title', 'name', 'regex', 'example', 'save', 'more', 'cancel']) key: key,
            },
          },
          base: storedRule((store, true, '-8')),
          cancel: () {},
          save: (value) async {
            saves.add(value);
            return saves.length > 1;
          },
        ),
      ),
    );

    await waitForFields(tester, '雪');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '^Part [0-9]+');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(saves.first['rule'], '[');
    expect(saves.last, {
      'id': -8,
      'name': '雪',
      'rule': '^Part [0-9]+',
      'example': 'Part 1',
      'serialNumber': -9,
      'enable': false,
    });
  });

  testWidgets('dictionary edit copies drafts, ignores invalid paste and retains a draft after a failed save', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final store = testStore('dictRules', [
      ['雪', '{{key}}', '', false, 7],
    ]);
    final original = {'name': '雪', 'urlRule': '{{key}}', 'showRule': '', 'enabled': false, 'sortNumber': 7};
    final pasted = {
      'name': '山海',
      'urlRule': '{{key}}\n😀',
      'showRule': '@CSS:span@text',
      'enabled': false,
      'sortNumber': 7,
    };
    var valid = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RuleEditPanel(
          config: {
            'background': 0xffffffff,
            'primary': 0xff000000,
            'accent': 0xff444444,
            'card': 0xffffffff,
            'text': 0xff111111,
            'editing': true,
            'original': '雪',
            'labels': {
              for (final key in ['title', 'name', 'url', 'show', 'save', 'copy', 'paste', 'more', 'cancel'])
                key: key,
            },
          },
          base: storedRule((store, false, '雪')),
          cancel: () {},
          save: (value) async {
            calls.add(MethodCall('save', value));
            throw PlatformException(code: 'disk full');
          },
          copy: (text) async {
            calls.add(MethodCall('copy', text));
          },
          paste: () async => valid ? jsonEncode({...pasted, 'enabled': true, 'sortNumber': 0}) : 'bad',
        ),
      ),
    );

    await waitForFields(tester, '雪');
    expect(find.text('雪'), findsOneWidget);
    expect(tester.getSize(find.byType(TextField).first).height, greaterThanOrEqualTo(57));
    await tester.enterText(find.byType(TextField).first, '  风  ');
    Future<void> menu(String key) async {
      await tester.tap(find.byTooltip('more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
    }

    await menu('copy');
    expect(calls.single.method, 'copy');
    expect(jsonDecode(calls.single.arguments), {...original, 'name': '  风  '});
    await menu('paste');
    await waitForFields(tester, '剪贴板内容不是规则');
    expect(find.text('剪贴板内容不是规则'), findsOneWidget);
    expect(find.text('  风  '), findsOneWidget);
    valid = true;
    await menu('paste');
    await waitForFields(tester, '山海');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.singleWhere((call) => call.method == 'save').arguments, pasted);
    expect(calls.last.method, 'save');
    expect(find.text('disk full'), findsOneWidget);
    expect(find.text('山海'), findsOneWidget);
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'save').length, 2);
    expect(calls.last.arguments, pasted);
  });
}
