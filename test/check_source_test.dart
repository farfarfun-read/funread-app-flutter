import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/check_source.dart';

void main() {
  testWidgets('source validation keeps a search path and requires the chapter prerequisites', (tester) async {
    const channel = MethodChannel('funread/checkSource');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
          'accent': 0xff0000ff, 'background': 0xffffffff,
          'seconds': '180', 'search': true, 'discover': false,
          'info': true, 'chapters': true, 'content': true,
          'labels': {'title': '校验', 'timeout': '超时', 'items': '校验项', 'search': '搜索',
            'discover': '发现', 'info': '详情', 'chapters': '目录', 'content': '正文', 'cancel': '取消', 'ok': '确定'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(288, 256));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: CheckSourcePanel()));
    await tester.pumpAndSettle();
    expect(find.text('180'), findsOneWidget);
    expect(calls.single.method, 'height');
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    List<bool> flags() => tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value!).toList();
    await tap('搜索');
    expect(flags(), [false, true, true, true, true]);
    await tap('发现');
    await tap('详情');
    expect(flags(), [true, false, false, false, false]);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).skip(3).every((c) => c.onChanged == null), isTrue);
    await tap('详情');
    await tap('目录');
    await tap('正文');
    await tap('目录');
    expect(flags(), [true, false, true, false, false]);
    await tester.enterText(find.byType(TextField), '3a7');
    await tap('确定');
    expect(calls.last.method, 'save');
    expect(calls.last.arguments, {'seconds': '37', 'search': true, 'discover': false,
      'info': true, 'chapters': false, 'content': false});
    await tap('取消');
    expect(calls.last.method, 'cancel');
  });
}
