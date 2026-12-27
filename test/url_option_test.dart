import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/url_option.dart';

void main() {
  test('editor preserves raw text, nested fields and the device insertion format', () {
    expect(urlOptionText({'webView': true}), '{\n  "webView": true\n}');
    expect(urlOptionText({'webView': false, 'method': ' ', 'headers': 'bad',
      'body': '[null]', 'retry': '2147483648'}), '{}');
    expect(jsonDecode(urlOptionText({
      'body': "[{z:1.0, a:'雪', b:null}]", 'headers': "{cookie:'a=b', other:[null, true]}",
    })), {
      'body': [{'z': 1, 'a': '雪'}], 'headers': {'cookie': 'a=b', 'other': [null, true]},
    });
    for (final body in [' q=雪 ', '<xml/>', '{]']) {
      expect(jsonDecode(urlOptionText({'body': body})), {'body': body});
    }
  });

  test('URL body keeps raw text and formats objects and arrays byte for byte', () {
    for (final (input, expected) in <(String?, String?)>[
      (' x=雪 😀 ', ' x=雪 😀 '),
      ('\t<xml/> ', '\t<xml/> '),
      ('\u00a0\u3000', null),
      (' {"key":"雪"} ', '{\n  "key": "雪"\n}'),
      (' [ { "key" : "value" } ] ', '[\n  {\n    "key": "value"\n  }\n]'),
      ('{]', '{]'),
      ('{:}', null),
      ('[]', '[]'),
      (null, null),
    ]) {
      final options = jsonDecode(urlOptionText({if (input != null) 'body': input})) as Map;
      final body = options['body'];
      expect(body is String || body == null ? body : const JsonEncoder.withIndent('  ').convert(body),
          expected, reason: input);
    }
  });

  testWidgets('URL parameters keep raw form data and only allow digits for retry', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('funread/urlOption');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'card': 0xffffffff, 'primary': 0xff000000,
          'text': 0xff111111, 'secondary': 0xff777777, 'accent': 0xff444444, 'charsets': ['UTF-8', 'GBK'],
          'labels': {'title': 'URL 参数', 'ok': '确定'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: UrlOptionPanel()));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('URL 参数')).style?.color, const Color(0xff777777));
    expect(tester.getTopLeft(find.text('useWebView')).dx, 64);
    await tester.tap(find.text('useWebView'));
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(8));
    expect(tester.getTopLeft(fields.first).dx, 36);
    expect(tester.getSize(fields.first).width, 248);
    expect(tester.getTopLeft(fields.at(1)).dy - tester.getTopLeft(fields.first).dy, 57);
    expect(tester.getCenter(find.text('method')).dy, greaterThan(tester.getCenter(fields.first).dy));
    expect(tester.widget<TextField>(fields.first).decoration?.enabledBorder?.borderSide.color,
      const Color(0xff444444));
    for (final (i, prefix, choice) in [(0, 'po', 'POST'), (1, 'gb', 'GBK')]) {
      await tester.enterText(fields.at(i), prefix);
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    const data = ['{"x":"雪"}', 'q=hello&n=1', 'json', '2x3', 'result', 'url + "😀"'];
    for (final (i, value) in data.indexed) {
      await tester.ensureVisible(fields.at(i + 2));
      await tester.enterText(fields.at(i + 2), value);
    }
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'save');
    expect(jsonDecode(calls.single.arguments as String), {
      'method': 'POST', 'charset': 'GBK', 'headers': {'x': '雪'}, 'body': data[1],
      'type': data[2], 'retry': 23, 'webJs': data[4], 'js': data[5], 'webView': true,
    });
    await tester.pumpWidget(const MaterialApp(home: UrlOptionPanel(key: ValueKey('cancel'))));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    expect(calls.last.method, 'cancel');
    expect(calls.last.arguments, isNull);
  });
}
