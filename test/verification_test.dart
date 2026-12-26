import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/verification.dart';

void main() {
  testWidgets('preview never sends the draft and toolbar submits exact text once', (tester) async {
    const channel = MethodChannel('funread/verification');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'toolbar': {
          'title': '输入验证码', 'subtitle': '书源甲', 'more': '更多', 'icon': pixel,
          'action': {'title': '确定', 'id': 1}, 'items': [{'title': '禁用', 'id': 2}],
        }, 'labels': {'code': '验证码'}, 'background': 0xffffffff, 'text': 0xff111111,
          'secondary': 0xff555555, 'accent': 0xff0077aa};
      }
      if (call.method == 'image') return pixel;
      calls.add(call);
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: VerificationPanel()));
    await tester.pumpAndSettle();
    expect(find.text('验证码'), findsOneWidget);
    expect(find.text('书源甲'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['menu', 'menu', 'item']);
    expect(calls.last.arguments, 2);
    calls.clear();
    const draft = ' 01 😀 雪 ';
    await tester.enterText(find.byType(TextField), draft);
    await tester.tap(find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(Image)));
    expect(calls.single.method, 'preview');
    expect(calls.single.arguments, isNull);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('确定'));
    }
    expect(calls, hasLength(2));
    expect(calls.last.method, 'submit');
    expect(calls.last.arguments, draft);
  });
}
