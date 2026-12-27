import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/main_navigation.dart';

import 'cover_fixture.dart';
import 'store.dart';

const _all = [0, 1, 2, 3];
const _group = 1 << 35;
const _shelf = {
  'tabs': [{'id': -1, 'name': '全部'}, {'id': _group, 'name': '分组'}],
  'loading': [], 'sort': 0, 'showTime': false, 'showUnread': true, 'folders': false,
  'folderRows': [], 'group': -1, 'layout': 0, 'position': 0,
};

class _Home {
  _Home(this.tester);
  final WidgetTester tester;
  final calls = <(String, String, Object?)>[];
  final configs = <String>[];

  Future<void> open(int selected) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final store = testStore('books', []);
    final icons = List.filled(4, coverFixture()['image']);
    final pages = {
      'navigation': {
        'labels': {'0': '书架', '1': '发现', '2': '订阅', '3': '我的'},
        'icons': icons, 'active': icons, 'inactive': 0xff777777,
        'eInk': true, 'divider': 0xff333333, 'bar': 0xffffffff,
        'state': {'pages': _all, 'selected': selected, 'pending': 9},
      },
      'shelf': {
        'labels': {'empty': '空书架', 'title': '书架', 'search': '搜索', 'more': '更多'},
        'icon': coverFixture()['image'], 'search': 10, 'actions': {20: '布局'}, 'shelf': _shelf,
      },
      'explore': {
        'labels': {'title': '搜索书源', 'empty': '空列表', 'group': '分组'},
      },
      'rss': {
        'labels': {'title': '搜索订阅', 'group': '分组', 'favorites': '收藏', 'rules': '规则订阅', 'settings': '设置'},
      },
      'my': {
        'labels': {'title': '个人中心', 'help': '帮助'},
        'service': {'running': false, 'address': ''}, 'choices': [], 'values': [], 'theme': '0',
        'rows': [{'key': 'bookmark', 'title': '书签'}],
      },
    };
    for (final page in pages.keys) {
      final channel = MethodChannel('funread/$page');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (page == 'shelf' && call.method == 'store') return store;
        if (call.method == 'artwork') return coverFixture();
        if (call.method == 'config') {
          configs.add(page);
          return {
            'primary': 0xff006622, 'accent': 0xff008800, 'background': 0xffffffff,
            'text': 0xff333333, 'secondary': 0xff666666, ...pages[page]!,
          };
        }
        calls.add((page, call.method, call.arguments));
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(padding: EdgeInsets.only(bottom: 20)),
      child: MainNavigation(),
    )));
    await settle(selected == 0 ? 0 : null);
  }

  Future<void> settle(int? position) async {
    if (position != null) {
      final tabs = find.byWidgetPredicate((widget) =>
          widget is DefaultTabController && widget.initialIndex == position);
      for (var i = 0; i < 100 && tabs.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(tabs, findsOneWidget);
    }
    await tester.pumpAndSettle();
  }

  Future<void> send(String page, Map state) async {
    final channel = MethodChannel('funread/$page');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name, channel.codec.encodeMethodCall(MethodCall('update', state)), null,
    );
    await settle(page == 'shelf' ? state['position'] : state['selected'] == 0 ? 0 : null);
  }

  Future<void> show(int selected, {List<int> pages = _all, int pending = 0}) =>
    send('navigation', {'pages': pages, 'selected': selected, 'pending': pending});

  Future<void> swipe(double dx) async {
    await tester.drag(find.byType(PageView), Offset(dx, 0));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('home keeps searches and channel handlers when tabs shift or the host goes back', (tester) async {
    final home = _Home(tester);
    await home.open(1);
    expect(tester.getSize(find.byType(MainNavigation)).height -
        tester.getSize(find.byType(PageView)).height, 56 + 20);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('搜索书源'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.tap(find.bySemanticsLabel('订阅'));
    expect(home.calls, [
      ('navigation', 'select', 1), ('navigation', 'select', 1), ('navigation', 'select', 2),
    ]);
    await home.show(2);
    expect(find.text('9'), findsNothing);
    expect(find.text('规则订阅'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '读报');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '读报');
    await tester.tap(find.bySemanticsLabel('我的'));
    expect(home.calls.last, ('navigation', 'select', 3));
    await home.show(3);
    expect(find.text('书签'), findsOneWidget);
    home.calls.clear();
    await home.show(0);
    expect(find.text('空书架'), findsOneWidget);
    await home.show(2, pages: [0, 2, 3], pending: 7);
    expect(home.calls, isEmpty);
    expect(find.text('7'), findsOneWidget);
    expect(find.bySemanticsLabel('发现'), findsNothing);
    expect(tester.widget<ImageIcon>(find.descendant(
      of: find.byType(Badge).at(1), matching: find.byType(ImageIcon),
    )).color, const Color(0xff008800));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '读报');
    final store = testStore('rssSources', [rssRow('one', '日报', '读报', 1)]);
    await home.send('rss', {'store': store, 'revision': 2});
    await waitForRows(tester, '日报', 1);
    expect(find.text('日报'), findsOneWidget);
    await home.show(2);
    expect(find.text('日报'), findsOneWidget);
    expect(home.configs.where((page) => page == 'rss'), hasLength(1));
    await home.show(3, pages: [0, 3]);
    expect(find.byType(Badge), findsNWidgets(2));
    expect(find.text('书签'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('书架'));
    expect(home.calls, [('navigation', 'select', 0)]);
    await home.show(0, pages: [0, 3]);
    expect(find.text('空书架'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shelf groups take priority and page swipes use visible tab IDs once', (tester) async {
    final home = _Home(tester);
    const pages = [0, 2, 3];
    await home.open(0);
    await home.show(0, pages: pages);
    await home.swipe(-550);
    expect(home.calls.single.$1, 'shelf');
    expect(home.calls.single.$2, 'tab');
    expect(home.calls.single.$3, {'id': _group, 'count': 0});
    await home.send('shelf', {..._shelf, 'position': 1, 'group': _group});
    await home.swipe(-550);
    expect(home.calls.last, ('navigation', 'swipe', 2));
    await home.show(2, pages: pages);
    expect(find.text('规则订阅'), findsOneWidget);
    home.calls.clear();
    await home.swipe(-550);
    expect(home.calls, [('navigation', 'swipe', 3)]);
    await home.show(3, pages: pages);
    expect(find.text('书签'), findsOneWidget);
    await home.swipe(550);
    await home.show(2, pages: pages);
    expect(home.calls, [('navigation', 'swipe', 3), ('navigation', 'swipe', 2)]);
    expect(find.text('规则订阅'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
