import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/book_management.dart';
import 'package:funread_app_flutter/library_backup.dart';

const colors = {
  'background': 0xffffffff, 'primary': 0xff335566, 'text': 0xff212121, 'accent': 0xff3577e3,
};

class _Library extends Fake implements Library {
  final calls = <(String, List<String>)>[];
  final options = <String, dynamic>{'sort': 0};
  final rows = <Map>[
    for (var i = 0; i < 4; i++) {
      'bookUrl': 'url$i', 'name': '书名$i', 'author': '作者$i', 'originName': '来源$i', 'origin': 'https://s$i',
      'kind': '分类$i', 'intro': i % 2 == 0 ? '介绍' : '隐藏', 'group': i == 1 ? 1 : 0, 'order': i,
    },
  ];
  Completer<void>? pending;

  @override
  Future<List<Map>> groups({bool all = false}) async => [
    {'groupId': -1, 'groupName': '全部', 'bookSort': -1},
    {'groupId': 1, 'groupName': '收藏', 'bookSort': 3},
  ];

  @override
  Future<List> shelf(Map options) async {
    if (options['group'] == 1) expect(options['sort'], 3);
    return [for (final row in rows) if (options['group'] == -1 || row['group'] == 1) {'key': row['bookUrl']}];
  }

  @override
  Future<List<Map>> books() async => rows;

  @override
  Future<void> orderBooks(List<Map> rows) => action('order', rows);

  Future<void> action(String name, List<Map> rows) async {
    calls.add((name, [for (final row in rows) row['name']]));
    if (name == 'title') options['openBookInfoByClickTitle'] = options['openBookInfoByClickTitle'] == false;
    await pending?.future;
  }
}

void main() {
  late _Library db;
  Future<void> open(WidgetTester tester, {int sort = 0}) async {
    db = _Library();
    db.options['sort'] = sort;
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: BookManagement(
      library: db, colors: colors, options: db.options, group: -1, confirm: (_) async => false, action: db.action,
    )));
    await tester.pumpAndSettle();
  }
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('窄屏筛选独立匹配六个字段，区间、反选和批量操作不改隐藏书籍', (tester) async {
    await open(tester);
    final input = find.byType(TextField);
    for (final field in ['书名1', '作者1', '来源1', 'https://s1', '分类1', 'HTTPS://s1']) {
      await tester.enterText(input, field);
      await tester.pumpAndSettle();
      expect(find.text('全选（0/${field.startsWith('HTTPS') ? 0 : 1}）'), findsOneWidget);
    }
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    await tap(tester, find.byType(Checkbox).at(0));
    await tap(tester, find.byType(Checkbox).at(3));
    await tap(tester, find.byTooltip('批量操作'));
    await tap(tester, find.text('选中所选区间'));
    expect(find.text('取消全选（4/4）'), findsOneWidget);
    await tester.enterText(input, '介绍');
    await tester.pumpAndSettle();
    expect(find.text('取消全选（2/2）'), findsOneWidget);
    await tap(tester, find.text('反选'));
    expect(find.text('全选（0/2）'), findsOneWidget);
    await tap(tester, find.text('全选（0/2）'));
    await tap(tester, find.byTooltip('批量操作'));
    await tap(tester, find.text('清理缓存'));
    expect(db.calls.single.$1, 'clear');
    expect(db.calls.single.$2, ['书名0', '书名2']);
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(find.text('取消全选（4/4）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从复选框滑动连续勾选，折返撤销超出区间的勾选', (tester) async {
    await open(tester);
    Offset checkbox(int index) => tester.getCenter(find.byType(Checkbox).at(index));
    final gesture = await tester.startGesture(checkbox(0));
    await gesture.moveTo(checkbox(1));
    await tester.pump();
    await gesture.moveTo(checkbox(3));
    await tester.pump();
    expect(find.text('取消全选（4/4）'), findsOneWidget);
    await gesture.moveTo(checkbox(1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('全选（2/4）'), findsOneWidget);
    final undo = await tester.startGesture(checkbox(1));
    await undo.moveTo(checkbox(0));
    await undo.up();
    await tester.pumpAndSettle();
    expect(find.text('全选（0/4）'), findsOneWidget);
  });

  testWidgets('点击标题可切换为选择，分组只统计可见勾选并服从分组排序', (tester) async {
    await open(tester);
    await tap(tester, find.text('书名0'));
    expect(db.calls.single.$1, 'info');
    await tap(tester, find.byIcon(Icons.more_vert).first);
    await tap(tester, find.byType(CheckedPopupMenuItem<String>));
    await tap(tester, find.text('书名0'));
    expect(find.text('全选（1/4）'), findsOneWidget);
    await tap(tester, find.byTooltip('分组'));
    await tap(tester, find.text('收藏').last);
    expect(find.text('全选（0/1）'), findsOneWidget);
    expect(find.text('书名0'), findsNothing);
    expect(find.text('书名1'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsOneWidget);
    await tap(tester, find.text('分组'));
    expect(db.calls.last.$1, 'group');
    expect(db.calls.last.$2, ['书名1']);
    await tap(tester, find.byTooltip('分组'));
    await tap(tester, find.text('全部').last);
    expect(find.text('全选（1/4）'), findsOneWidget);
  });

  testWidgets('按筛选结果拖动只保存可见列表，写入过程中禁止再次操作', (tester) async {
    await open(tester, sort: 3);
    await tester.enterText(find.byType(TextField), '介绍');
    await tester.pumpAndSettle();
    tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    expect(find.byTooltip('批量操作'), findsNothing);
    db.pending = Completer<void>();
    await tester.tap(find.byTooltip('保存排序'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    db.pending!.complete();
    await tester.pumpAndSettle();
    expect(db.calls.single.$1, 'order');
    expect(db.calls.single.$2, ['书名2', '书名0']);
  });

  testWidgets('批量书源选择器只列出已启用且可搜索的书源，可按分组过滤', (tester) async {
    Map? chosen;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () async {
        chosen = await pickBatchSource(context, colors, [
          for (var i = 0; i < 5; i++) {
            'bookSourceName': '站点$i', 'bookSourceUrl': 'https://source$i', 'bookSourceGroup': '分组$i',
            'enabled': i == 0 ? 0 : 1, 'searchUrl': i == 1 ? '' : 'search', 'bookSourceType': i == 2 ? 3 : 0,
          },
        ], 0, (_) async {});
      }, child: const Text('选择'),
    ))));
    await tap(tester, find.text('选择'));
    expect(find.textContaining('站点'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), '分组4');
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining('站点'));
    expect(chosen?['bookSourceUrl'], 'https://source4');
  });

  test('原版批量换源间隔和标题点击开关往返且过滤无效偏好', () {
    final settings = androidSettings({'openBookInfoByClickTitle': false, 'batchChangeSourceDelay': 9999});
    expect(settings['batchChangeSourceDelay'], 9999);
    expect(settings['openBookInfoByClickTitle'], false);
    final xml = androidConfig(settings);
    expect(xml, contains('name="batchChangeSourceDelay" value="9999"'));
    expect(xml, contains('name="openBookInfoByClickTitle" value="false"'));
    expect(portableSettings({'openBookInfoByClickTitle': 1, 'batchChangeSourceDelay': 10000}), isEmpty);
  });
}
