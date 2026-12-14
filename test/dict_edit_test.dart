import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/dict_edit.dart';

void main() {
  testWidgets('dictionary edit copies drafts, ignores invalid paste and closes after a failed save', (tester) async {
    const channel = MethodChannel('funread/dictEdit');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final original = {'name': '雪', 'url': '{{key}}', 'show': ''};
    final pasted = {'name': '山海', 'url': '{{key}}\n😀', 'show': '@CSS:span@text'};
    bool valid = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'card': 0xffffffff, 'text': 0xff111111,
          'labels': {for (final key in ['title', 'name', 'url', 'show', 'save', 'copy', 'paste', 'more', 'cancel']) key: key},
          'save': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
        };
      }
      if (call.method == 'load') return original;
      if (call.method == 'paste') return valid ? pasted : null;
      calls.add(call);
      if (call.method == 'save') throw PlatformException(code: 'disk full');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: DictEditPanel()));
    await tester.pumpAndSettle();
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
    expect(calls.single.arguments, {...original, 'name': '  风  '});
    await menu('paste');
    expect(find.text('  风  '), findsOneWidget);
    valid = true;
    await menu('paste');
    await tester.tap(find.byTooltip('save'));
    await tester.pumpAndSettle();
    expect(calls.singleWhere((call) => call.method == 'save').arguments, pasted);
    expect(calls.last.method, 'cancel');
  });
}
