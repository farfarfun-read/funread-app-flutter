import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/tap_grid.dart';

void main() {
  testWidgets('tap grid maps the nine physical cells to persisted actions', (tester) async {
    final items = ['无操作', '菜单', ...List.generate(9, (i) => '位置$i'), '目录', '搜索', '同步', '朗读'];
    final actions = <List<int>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TapGridScreen(
            actions: items,
            cells: List.generate(9, (i) => i == 4 ? 0 : i + 1),
            save: actions.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    final buttons = find.byType(InkWell);
    expect(tester.getRect(buttons.at(1)), const Rect.fromLTWH(6, 48, 258, 178));
    expect(tester.getRect(buttons.at(9)), const Rect.fromLTWH(535, 416, 259, 178));
    for (var i = 0; i < 9; i++) {
      final position = find.text(i == 4 ? '菜单' : '位置$i');
      final center = tester.getCenter(position);
      expect(center.dx, closeTo(800 / 3 * (i % 3 + .5), 4));
      expect(center.dy, closeTo(45 + 552 / 3 * (i ~/ 3 + .5), 1));
      final selected = i == 4
          ? 1
          : i == 8
          ? 14
          : 0;
      await tester.tap(position);
      await tester.pumpAndSettle();
      final option = find.widgetWithText(SimpleDialogOption, items[selected]);
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(actions.last[i], selected - 1);
    }
    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, '无操作'));
    await tester.pumpAndSettle();
    expect(find.text('至少保留一个菜单区域'), findsOneWidget);
    expect(actions, hasLength(9));
    expect(find.text('无操作'), findsNWidgets(7));
    expect(find.text('朗读'), findsOneWidget);
    expect(find.text('位置4'), findsNothing);
    expect(find.text('菜单'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
  });
}
