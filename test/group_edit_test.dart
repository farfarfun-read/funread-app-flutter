import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/group_edit.dart';

void main() {
  for (final canDelete in [true, false]) {
    testWidgets('group draft survives cancelled cover picker and failed save (delete=$canDelete)', (tester) async {
      final pick = Completer<String?>();
      final saves = <(String, int, bool, String?)>[];
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showDialog<bool>(context: context, builder: (_) => GroupEditPanel(
          group: const {'groupName': '雪', 'cover': 'old', 'bookSort': 99, 'enableRefresh': 1},
          canDelete: canDelete, sorts: const ['阅读时间', '更新时间'],
          pick: () => pick.future,
          save: (name, sort, refresh, cover) async {
            saves.add((name, sort, refresh, cover));
            if (saves.length == 1) throw const FormatException('保存失败');
          },
        )), child: const Text('打开'),
      )))));
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      await tap(find.text('打开'));
      expect(find.text('删除'), canDelete ? findsOneWidget : findsNothing);
      expect(find.text('跟随书架排序'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '雪😀');
      await tap(find.text('允许下拉更新'));
      await tap(find.byType(DropdownButton<int>));
      await tap(find.text('更新时间').last);
      await tester.tap(find.text('分组封面'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.tap(find.text('确定'));
      expect(saves, isEmpty);
      pick.complete(canDelete ? 'new' : null);
      await tester.pumpAndSettle();
      await tap(find.text('确定'));
      expect(saves.single, ('雪😀', 1, false, canDelete ? 'new' : 'old'));
      expect(find.textContaining('保存失败'), findsOneWidget);
      await tap(find.byTooltip('清除封面'));
      await tap(find.text('确定'));
      expect(saves.last, ('雪😀', 1, false, null));
      expect(find.byType(GroupEditPanel), findsNothing);
    });
  }
}
