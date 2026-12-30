import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/library_sources.dart';

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};

class _Library extends Fake implements Library {
  final actions = <String>[];

  @override
  Future<void> changeSources(bool rss, List<Map> rows, String action, {String? group}) async {
    actions.add('$action ${rows.single[rss ? 'sourceName' : 'bookSourceName']}');
  }

  @override
  Stream<Set<String>> get changes => const Stream.empty();

  @override
  Future<List<Map>> allSources(bool rss) async => [
    for (var i = 0; i < 20; i++) {
      (rss ? 'sourceName' : 'bookSourceName'): '条目$i',
      (rss ? 'sourceUrl' : 'bookSourceUrl'): 'https://s$i.invalid',
      'lastUpdateTime': i, 'enabled': 1,
    },
  ];

  @override
  Future<List<Map>> rules(String kind) async => [
    for (var i = 0; i < 20; i++) {
      'id': '$i', 'name': '条目$i', 'rule': '规则$i', 'enabled': true, 'isEnabled': true,
    },
  ];

  @override
  Future<Map> sources(String kind, String search) async => {'groups': [], 'items': await rules(kind)};
}

void main() {
  final db = _Library();
  Future<void> open(WidgetTester tester, int page, {String? selectedRule}) async {
    await tester.pumpWidget(MaterialApp(home: page < 3 ? LibraryRules(
      library: db, initialTab: page, selectedRule: selectedRule, colors: _colors,
      importRules: (_, _) async {}, help: (_) async {},
    ) : LibrarySources(
      library: db, manage: true, read: (_) async {}, colors: _colors, importJson: (_, {expected}) async {},
      rssHome: page == 4 ? (rules: () {}, importLink: (String _) async {}) : null,
    )));
    await tester.pumpAndSettle();
  }

  final list = find.byType(ReorderableListView);
  final boxes = find.descendant(of: list, matching: find.byType(Checkbox));
  for (final (page, title) in ['替换净化', 'TXT 目录', '字典', '书源', '订阅源'].indexed) {
    testWidgets('$title 窄屏操作菜单按原顺序显示，附加操作有独立入口', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      await open(tester, page);
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      List<String> entries<T>() => tester.widgetList<Text>(find.descendant(
        of: find.byType(PopupMenuItem<T>), matching: find.byType(Text),
      )).map((w) => w.data!).toList();
      if (page <= 2) {
        expect(tester.getCenter(find.byType(Switch).first).dx, page == 2 ? 210 : 202);
      }
      if (page <= 1) {
        await tap(find.descendant(of: list, matching: find.byTooltip('更多选项')).first);
        expect(entries<String>(), ['置顶', '置底', '删除', if (page == 0) '更多']);
        if (page == 0) {
          await tap(find.text('更多'));
          expect(entries<String>(), ['测试', '复制']);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      final button = find.byTooltip('批量操作');
      await tap(button);
      expect(entries<int>(), isEmpty);
      await tap(boxes.first);
      await tap(button);
      expect(entries<int>(), [
        '启用所选', '禁用所选',
        if (page >= 3) ...['添加分组', '移除分组'],
        if (page == 3) ...['启用发现', '禁用发现'],
        if (page == 0 || page >= 3) ...['置顶所选', '置底所选'],
        '导出所选',
        if (page >= 3) '分享选中源',
        if (page == 3) '校验所选',
        if (page >= 3) '选中所选区间',
        '更多',
      ]);
      final first = tester.getRect(find.byType(PopupMenuItem<int>).first);
      expect(first.left, 124);
      expect(first.size, const Size(196, 48));
      await tap(find.text('更多'));
      expect(entries<int>(), page < 3 ? ['分享所选', '复制所选'] : [if (page == 4) '校验所选', '复制', '替换全部分组']);
    });

    testWidgets('$title 勾选区滑选、反向取消、无障碍点击与普通滚动互不干扰', (tester) async {
      await open(tester, page);
      Offset box(int i) => tester.getCenter(boxes.at(i));
      void check(List<bool> expected) {
        expect(tester.widgetList<Checkbox>(boxes).take(expected.length).map((item) => item.value), expected);
        expect(find.text('全选（${expected.where((item) => item).length}/20）'), findsOneWidget);
      }
      final label = find.semantics.byLabel('条目0');
      expect(label.evaluate().single, isSemantics(hasCheckedState: true, hasTapAction: true, isChecked: false));
      tester.semantics.tap(label);
      await tester.pumpAndSettle();
      check([true, false]);
      await tester.tap(boxes.first);
      await tester.pumpAndSettle();
      check([false, false]);
      final drag = await tester.startGesture(box(0));
      await drag.moveTo(box(3));
      await tester.pump();
      check([true, true, true, true]);
      await drag.moveTo(box(1));
      await drag.up();
      await tester.pumpAndSettle();
      check([true, true, false, false]);
      final undo = await tester.startGesture(box(1));
      await undo.moveTo(box(0));
      await undo.up();
      await tester.pumpAndSettle();
      check([false, false, false, false]);
      await tester.dragFrom(Offset(80, box(3).dy), const Offset(0, -130));
      await tester.pumpAndSettle();
      expect(tester.widget<ReorderableListView>(list).scrollController!.offset, greaterThan(0));
      check([false, false]);
    });
  }

  testWidgets('打开批量菜单后底层书源列表刷新，旧菜单不会更改新列表', (tester) async {
    db.actions.clear();
    await open(tester, 3);
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap(boxes.at(1));
    await tap(find.byTooltip('批量操作'));
    tester.widget<TextField>(find.byType(TextField)).onChanged!('条目1');
    await tester.pumpAndSettle();
    await tap(find.text('禁用所选'));
    expect(db.actions, isEmpty);
    expect(find.text('全选（1/11）'), findsOneWidget);
    await tap(find.byTooltip('批量操作'));
    await tap(find.text('禁用所选'));
    expect(db.actions, ['禁用 条目1']);
  });

  testWidgets('在列表下沿保持滑选可继续滚动并勾选新显示的行，抬手立即停止', (tester) async {
    await open(tester, 3);
    final scroll = tester.widget<ReorderableListView>(list).scrollController!;
    final start = tester.getCenter(boxes.first);
    final drag = await tester.startGesture(start);
    await drag.moveTo(Offset(start.dx, tester.getBottomLeft(list).dy - 4));
    await tester.pump();
    int count() => int.parse(tester.widget<Text>(find.textContaining('/20）')).data!.split('（').last.split('/').first);
    final before = count();
    expect(before, greaterThan(1));
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 45));
    }
    expect(scroll.offset, greaterThan(80));
    expect(count(), greaterThan(before));
    await drag.up();
    await tester.pumpAndSettle();
    final after = scroll.offset;
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.offset, after);
  });

  testWidgets('滑选时筛选条件发生变化则停止手势，后续移动不改新列表', (tester) async {
    await open(tester, 4);
    final drag = await tester.startGesture(tester.getCenter(boxes.first));
    await drag.moveTo(tester.getCenter(boxes.at(2)));
    await tester.pump();
    expect(find.text('全选（3/20）'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '条目1');
    await tester.pumpAndSettle();
    expect(find.text('全选（1/11）'), findsOneWidget);
    expect(tester.widget<Checkbox>(boxes.first).value, isTrue);
    await drag.moveTo(tester.getCenter(boxes.at(3)));
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('全选（1/11）'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('全选（3/20）'), findsOneWidget);
  });

  testWidgets('TXT 单选对话框沿单选按钮滑动只滚动，不改变选中的规则', (tester) async {
    await open(tester, 1, selectedRule: '规则0');
    final radios = find.byType(Radio<Map>);
    await tester.dragFrom(tester.getCenter(radios.at(3)), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.widget<ReorderableListView>(list).scrollController!.offset, greaterThan(0));
    expect(tester.widget<RadioGroup<Map>>(find.byType(RadioGroup<Map>)).groupValue?['rule'], '规则0');
    expect(boxes, findsNothing);
  });
}
