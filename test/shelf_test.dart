import 'package:funread_app_flutter/api.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf.dart';
import 'package:funread_app_flutter/library_backup.dart';

import 'store.dart';
import 'cover_fixture.dart';

void main() {
  test('原版可见标签位置往返，优先保留现有分组，失效位置和文件夹回退', () {
    const groups = [{'groupId': -2}, {'groupId': 1}, {'groupId': -1}];
    final options = androidSettings({'saveTabPosition': 1});
    expect(visibleShelfGroup(groups, options), 1);
    expect(androidConfig(options), contains('name="saveTabPosition" value="1"'));
    expect(visibleShelfGroup(groups, {...options, 'group': -1}), -1);
    expect(visibleShelfGroup(groups, {...options, 'group': 9, 'saveTabPosition': 3}), -2);
    expect(visibleShelfGroup(groups, {...options, 'folders': true}), -100);
    expect(visibleShelfGroup([], options), -1);
    expect(portableSettings({'saveTabPosition': -1}), isEmpty);
  });

  testWidgets('shelf reads and edits by identity, swipes tabs and enters folders', (tester) async {
    final handle = testStore('books', [
      [
        'local',
        '',
        'loc_book',
        '',
        '雪',
        '甲',
        null,
        null,
        null,
        null,
        null,
        null,
        null,
        256,
        0,
        'Chapter 9',
        0,
        0,
        0,
        9,
        'Chapter 1',
        0,
        0,
        0,
        null,
        true,
        0,
        0,
        null,
        null,
        0,
      ],
    ]);
    const shelf = {'loading': [], 'sort': 0, 'showTime': false, 'showUnread': true};
    Future<void> settle(Finder visible) async {
      await tester.pump();
      for (var i = 0; i < 100 && visible.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    final calls = <MethodCall>[];
    final config = {
      'labels': {'empty': '空书架', 'cover': '封面', 'title': '书架', 'search': '搜索', 'more': '更多'},
      'primary': 0xff006622,
      'icon': coverFixture()['image'],
      'search': 10,
      'actions': {20: '布局'},
      'background': 0xffffffff,
      'text': 0xff333333,
      'secondary': 0xff666666,
      'accent': 0xff006622,
      'shelf': {
        ...shelf,
        'folders': false,
        'folderRows': [],
        'tabs': [
          {'id': -1, 'name': '全部'},
          {'id': 1 << 35, 'name': '分组'},
        ],
        'group': -1,
        'layout': 0,
        'count': 2,
        'position': 0,
        'refresh': true,
      },
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Future<void> show(Map data) => tester.pumpWidget(
      MaterialApp(
        home: ShelfView(
          config: config,
          data: {
            ...data,
            'items': [...data['folderRows'] as List, ...shelfRows((handle, data))],
          },
          scroll: scroll,
          loading: const {},
          invoke: (method, [value]) async {
            calls.add(MethodCall(method, value));
          },
          cover: (row) =>
              row['folder'] == null ? Icon(Icons.book, semanticLabel: row['name']) : const Icon(Icons.folder),
        ),
      ),
    );
    await show(config['shelf'] as Map);
    await settle(find.text('Chapter 1'));
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(tester.widget<Icon>(find.byIcon(Icons.book)).semanticLabel, '雪');
    expect(find.byType(AndroidView), findsNothing);
    await tester.tap(find.text('雪'));
    expect(calls.single.method, 'read');
    expect(calls.single.arguments, {'group': -1, 'key': 'local'});
    await tester.longPress(find.text('雪'));
    expect(calls.last.method, 'info');
    await tester.drag(find.byType(ListView), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, {'id': 1 << 35, 'count': 1});
    await tester.longPress(find.text('分组'));
    expect(calls.last.method, 'editFolder');
    expect(calls.last.arguments, 1 << 35);
    await tester.tap(find.text('全部'));
    expect(calls.last.method, 'tab');
    expect(calls.last.arguments, {'id': -1, 'count': 1});
    await tester.tap(find.byTooltip('搜索'));
    expect(calls.last.method, 'item');
    expect(calls.last.arguments, 10);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'item');
    expect(calls.last.arguments, 20);
    await show(const {
      ...shelf,
      'folders': true,
      'tabs': [],
      'folderTitle': '',
      'folderRows': [
        {'folder': 4, 'name': '收藏'},
      ],
      'group': -100,
      'layout': 1,
      'count': 1,
    });
    await settle(find.text('收藏'));
    expect(find.text('书架'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('Chapter 1'), findsNothing);
    expect(find.byIcon(Icons.folder), findsOneWidget);
    await tester.tap(find.text('收藏'));
    expect(calls.last.method, 'folder');
    expect(calls.last.arguments, 4);
    await tester.longPress(find.text('收藏'));
    expect(calls.last.method, 'editFolder');
    await show(const {
      ...shelf,
      'folders': true,
      'tabs': [],
      'folderTitle': '收藏',
      'folderRows': [],
      'group': 4,
      'layout': 1,
    });
    await settle(find.text('书架(收藏)'));
    expect(find.text('书架(收藏)'), findsOneWidget);
    expect(find.text('空书架'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
