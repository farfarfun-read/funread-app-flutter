import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/text_prompt.dart';

void main() {
  Future<List<MethodCall>> open(WidgetTester tester, {bool group = false, bool password = false}) async {
    const channel = MethodChannel('funread/textPrompt');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'initial': '', 'hint': 'type', 'message': '', 'cancel': true, 'password': password,
          'customGroup': group, 'deletable': !group,
          'options': password ? <String>[] : ['First', 'Second book', 'Other'],
          'card': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff555555,
          'background': 0xffffffff, 'primary': 0xff334455, 'accent': 0xff334455,
          'labels': {for (final key in ['title', 'add', 'summary', 'delete', 'cancel', 'ok', 'extra']) key: key},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: TextPromptPanel()));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('filter by word, delete immediately, then cancel without importing', (tester) async {
    final calls = await open(tester);
    await tester.enterText(find.byType(TextField), 'BO');
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second book'), findsOneWidget);
    await tester.tap(find.byTooltip('delete'));
    await tester.pumpAndSettle();
    expect(find.text('Second book'), findsNothing);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['delete', 'cancel']);
    expect(calls.first.arguments, 'Second book');
  });

  testWidgets('group selection and draft survive an extra action', (tester) async {
    final calls = await open(tester, group: true);
    await tester.tap(find.text('add'));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EXTRA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['extra', 'save']);
    expect(calls.last.arguments, {'value': 'First', 'append': true});
  });

  for (final cancel in [false, true]) {
    testWidgets('password dismissal sends no draft, cancel=$cancel', (tester) async {
      final calls = await open(tester, password: true);
      expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
      await tester.enterText(find.byType(TextField), 'temporary');
      if (cancel) {
        await tester.tap(find.text('CANCEL'));
      } else {
        await tester.tapAt(const Offset(4, 4));
      }
      await tester.pumpAndSettle();
      expect(calls.single.method, cancel ? 'cancel' : 'dismiss');
      expect(calls.single.arguments, isNull);
    });
  }
}
