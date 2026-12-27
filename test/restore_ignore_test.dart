import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/restore_ignore.dart';

void main() {
  testWidgets('toggling restore exclusions changes only the addressed group on each tap', (tester) async {
    final calls = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: RestoreIgnorePanel(
          items: const ['主题', '主题', '本地书籍'],
          initial: const [false, true, false],
          save: (index, value) async {
            calls.add((index, value));
            if (calls.length == 3) throw '保存失败';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getRect(find.byType(CheckboxListTile).first);
    expect(first.top, 54);
    expect(first.height, 48);
    await tester.tap(find.text('主题').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(calls, [(1, false), (2, true)]);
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
