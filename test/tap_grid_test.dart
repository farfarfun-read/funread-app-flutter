import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_choice.dart';
import 'package:funread_app_flutter/reading_settings.dart';
import 'package:funread_app_flutter/tap_grid.dart';

void main() {
  testWidgets('点击区域沿用原版动作顺序，允许移动菜单，退出时补回缺失的菜单', (tester) async {
    final actions = <List<int>>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Navigator.of(tester.element(find.byType(Scaffold))).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(body: TapGridScreen(
        cells: const [2, 2, 1, 2, 0, 1, 2, 1, 1],
        actions: tapLabels,
        save: actions.add,
      )),
    ));
    await tester.pumpAndSettle();
    final buttons = find.byType(InkWell);
    expect(tester.getRect(buttons.at(1)), const Rect.fromLTWH(6, 48, 258, 178));
    expect(tester.getRect(buttons.at(9)), const Rect.fromLTWH(535, 416, 259, 178));
    Future<void> choose(int index, String name) async {
      await tester.tap(buttons.at(index + 1));
      await tester.pumpAndSettle();
      final dialog = find.byType(ReaderChoiceList);
      final choice = tester.widget<ReaderChoiceList>(dialog);
      expect(choice.selector, isTrue);
      expect(choice.config['items'], hasLength(15));
      expect(choice.config['items'][6], '上一段');
      final option = find.descendant(of: dialog, matching: find.text(name));
      await tester.scrollUntilVisible(option, 160,
        scrollable: find.descendant(of: dialog, matching: find.byType(Scrollable)));
      await tester.tap(option);
      await tester.pumpAndSettle();
    }
    await tester.tap(buttons.at(5));
    await tester.pumpAndSettle();
    expect(find.text('选择操作'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    await choose(4, '无操作');
    expect(actions, isEmpty);
    await choose(0, '菜单');
    expect(actions.single, [0, 2, 1, 2, -1, 1, 2, 1, 1]);
    for (var i = 1; i < 9; i++) {
      await choose(i, '上一段');
      expect(actions.last[i], 15);
    }
    await choose(0, '全文搜索');
    expect(actions.last[0], 0);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(actions.last, [19, 15, 15, 15, 0, 15, 15, 15, 15]);
    expect(find.textContaining('自动恢复中间区域为菜单'), findsOneWidget);
  });
}
