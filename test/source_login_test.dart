import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/source_login.dart';

void main() {
  testWidgets('web login confirms the active source with the original check icon', (tester) async {
    const channel = MethodChannel('funread/webLogin');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'primary': 0xff003344, 'title': '登录 雪😀', 'labels': {'ok': 'OK'},
          'check': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')};
      }
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 288, height: 56, child: WebLoginActions()))));
    await tester.pumpAndSettle();
    expect(find.text('登录 雪😀'), findsOneWidget);
    await tester.tap(find.byTooltip('OK'));
    await tester.pumpAndSettle();
    expect(calls, ['confirm']);
  });

  testWidgets('browser updates document title without losing source or verification', (tester) async {
    const channel = MethodChannel('funread/browserActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'primary': 0xff003344, 'title': 'Loading', 'subtitle': 'CI Web', 'labels': {'ok': 'OK'},
          'check': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')};
      }
      actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 200, height: 56, child: WebLoginActions.browser()))));
    await tester.pumpAndSettle();
    expect(find.text('Loading'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('title', 'CI Document 雪')), null);
    await tester.pumpAndSettle();
    expect(find.text('CI Document 雪'), findsOneWidget);
    expect(find.text('CI Web'), findsOneWidget);
    expect(find.text('Loading'), findsNothing);
    await tester.tap(find.byTooltip('OK'));
    await tester.pumpAndSettle();
    expect(actions, ['confirm']);
  });

  testWidgets('RSS exposes favorite only after article load and tracks saved state', (tester) async {
    const channel = MethodChannel('funread/browserActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'primary': 0xff003344, 'title': '文章', 'star': '',
          'labels': {'refresh': '刷新', 'save': '收藏', 'saved': '已收藏'},
          'refresh': icon, 'save': icon, 'saved': icon};
      }
      actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 152, height: 56, child: WebLoginActions.browser()))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('收藏'), findsNothing);
    await tester.tap(find.byTooltip('刷新'));
    for (final entry in {'save': '收藏', 'saved': '已收藏'}.entries) {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('star', entry.key)), null);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(entry.value));
    }
    expect(actions, ['refresh', 'favorite', 'favorite']);
  });

  testWidgets('source login keeps duplicate names ordered, masks secrets and routes buttons', (tester) async {
    const channel = MethodChannel('funread/sourceLogin');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'title': '登录 雪', 'labels': {'ok': '提交', 'more': '更多', 'header': '登录头', 'remove': '删除登录头', 'log': '日志'},
          'check': base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'text': 0xff333333, 'background': 0xffffffff, 'primary': 0xff223344,
          'accent': 0xff2244aa, 'button': 0x63acacac, 'pressed': 0x63858585,
          'rows': [
            {'index': 0, 'type': 'text', 'title': 'User', 'value': '雪'},
            {'index': 1, 'type': 'password', 'title': 'Pass', 'value': 'demo'},
            {'index': 2, 'type': 'button', 'title': 'Check', 'grow': 1.0},
            {'index': 3, 'type': 'button', 'title': 'Help', 'wrap': true},
            {'index': 4, 'type': 'unknown'},
            {'index': 5, 'type': 'text', 'title': 'User', 'value': '雪'},
          ],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SourceLoginFields()));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    expect(fields, findsNWidgets(3));
    expect(tester.getTopLeft(find.byType(TextFormField).first).dx, 7);
    expect(tester.widget<EditableText>(fields.first).style.fontSize, 18);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.decoration!.floatingLabelStyle!.color, const Color(0xff2244aa));
    final button = tester.widget<Material>(find.byWidgetPredicate(
      (widget) => widget is Material && widget.color == const Color(0x63acacac)).last);
    expect(button.borderRadius, BorderRadius.circular(16));
    expect(button.color, const Color(0x63acacac));
    expect(tester.renderObject<RenderParagraph>(find.text('Help')).didExceedMaxLines, isFalse);
    expect(tester.widget<EditableText>(fields.at(1)).obscureText, isTrue);
    expect(tester.getCenter(find.text('Help')).dy, greaterThan(tester.getCenter(find.text('Check')).dy));
    await tester.enterText(fields.first, '一\n二');
    await tester.enterText(fields.last, 'last');
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    final values = ['一\n二', 'demo', null, null, null, 'last'];
    expect(calls.single.method, 'button');
    expect(calls.single.arguments, {'index': 2, 'values': values});
    for (final action in {'登录头': 'header', '删除登录头': 'remove', '日志': 'log'}.entries) {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action.key));
      await tester.pumpAndSettle();
      expect(calls.last.method, action.value);
      expect(calls.last.arguments, isNull);
    }
    await tester.tap(find.byTooltip('提交'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'submit');
    expect(calls.last.arguments, {'values': values});
  });
}
