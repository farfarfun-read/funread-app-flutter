import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/url_option.dart';

void main() {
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
    expect(calls.single.arguments, {
      'method': 'POST', 'charset': 'GBK', 'headers': data[0], 'body': data[1],
      'type': data[2], 'retry': '23', 'webJs': data[4], 'js': data[5], 'webView': true,
    });
    await tester.pumpWidget(const MaterialApp(home: UrlOptionPanel(key: ValueKey('cancel'))));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    expect(calls.last.method, 'cancel');
    expect(calls.last.arguments, isNull);
  });
}
