import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/restore_ignore.dart';

void main() {
  testWidgets('toggling restore exclusions changes only the addressed group on each tap', (tester) async {
    const channel = MethodChannel('funread/restoreIgnore');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'accent': 0xff0000ff,
          'background': 0xffffffff, 'labels': {'title': '恢复忽略'},
          'items': ['主题', '主题', '本地书籍'], 'checked': [false, true, false],
        };
      }
      calls.add(call);
      if (calls.length == 3) throw PlatformException(code: 'write', message: '保存失败');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: RestoreIgnorePanel()));
    await tester.pumpAndSettle();
    final first = tester.getRect(find.byType(CheckboxListTile).first);
    expect(first.top, 54);
    expect(first.height, 48);
    await tester.tap(find.text('主题').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['check', 'check']);
    expect(calls.map((c) => c.arguments), [{'index': 1, 'value': false}, {'index': 2, 'value': true}]);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [false, false, true]);
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isTrue);
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsNothing);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isFalse);
  });
}
