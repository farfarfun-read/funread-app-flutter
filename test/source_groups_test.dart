import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/source_groups.dart';
import 'package:funread_app_flutter/source_reader.dart' show ExploreCategoriesCache;
import 'package:funread_app_flutter/explore.dart' show ExploreListState;
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/reader_theme.dart' show ReaderSearchField, ReaderTheme;
import 'package:funread_app_flutter/library_sources.dart' show LibrarySources, managedSources, networkImportDialog, selectSourceInterval;

void main() {
  Future<void> waitUntil(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue);
  }

  test('书源、订阅源和替换规则的分组管理、建议和分组菜单使用相同中文排序', () async {
    final directory = await Directory.systemTemp.createTemp('source-group-order-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await Library.open(directory.path, 'zh_CN');
    addTearDown(db.close);
    const names = '雪，阿;西,北；雪';
    await db.importSources(false, false, [
      {'bookSourceUrl': 'a', 'bookSourceName': '书库', 'bookSourceGroup': names},
    ]);
    await db.importSources(true, false, [
      {'sourceUrl': 'b', 'sourceName': '书讯', 'sourceGroup': names},
    ]);
    await db.importRules('replaceRule', [
      {'name': '替换', 'pattern': 'a', 'replacement': 'b', 'group': names},
    ]);
    for (final table in ['book_sources', 'rssSources', 'replace_rules']) {
      expect(await db.sourceGroups(table), ['阿', '北', '西', '雪'], reason: table);
    }
  });

  testWidgets('批量分组按名称或单词开头筛选建议，选择后提交原名称', (tester) async {
    const colors = {'background': 0xfff6f7fb, 'primary': 0xff2438cf, 'accent': 0xff015cff, 'text': 0xff222222};
    String? selected;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(
      onPressed: () async => selected = await sourceGroupInput(context, colors, '添加分组',
          suggestions: const ['Alpha', 'Cat Alpha', 'Natalie', '中文分组']),
      child: const Text('打开'),
    )))));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap(find.text('打开'));
    final input = find.byType(TextField);
    await tap(input);
    expect(find.text('Natalie'), findsOneWidget);
    await tester.enterText(input, 'aL');
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Cat Alpha'), findsOneWidget);
    expect(find.text('Natalie'), findsNothing);
    await tester.enterText(input, '分组');
    await tester.pumpAndSettle();
    expect(find.text('中文分组'), findsNothing);
    await tester.enterText(input, 'cat a');
    await tester.pumpAndSettle();
    await tap(find.text('Cat Alpha'));
    await tap(find.text('确定'));
    expect(selected, 'Cat Alpha');
  });

  testWidgets('网络导入保留内网 HTTP 地址，分类隔离历史，按前缀筛选且删除后不再建议', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const colors = {'background': 0xfff6f7fb, 'primary': 0xff2438cf, 'accent': 0xff015cff, 'text': 0xff222222};
    const url = 'http://10.0.2.2:7654/book-source.json';
    String? value;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: Column(
      children: [
        for (final kind in ['bookSource', 'rssSource'])
          TextButton(onPressed: () async => value = await networkImportDialog(context, kind, colors), child: Text(kind)),
      ],
    )))));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap(find.text('bookSource'));
    expect(find.text('url'), findsOneWidget);
    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor, const Color(0xfff6f7fb));
    expect(Theme.of(tester.element(find.byType(TextField))).primaryColor, const Color(0xff2438cf));
    await tester.enterText(find.byType(TextField), ' $url ');
    await tap(find.text('确定'));
    expect(value, url);
    await tap(find.text('rssSource'));
    await tap(find.byType(TextField));
    expect(find.text(url), findsNothing);
    await tap(find.text('取消'));
    await tap(find.text('bookSource'));
    await tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'book-source');
    await tester.pumpAndSettle();
    expect(find.text(url), findsNothing);
    await tester.enterText(find.byType(TextField), 'HTTP://10');
    await tester.pumpAndSettle();
    await tap(find.text(url));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, url);
    await tap(find.text('取消'));
    await tap(find.text('bookSource'));
    await tap(find.byType(TextField));
    await tap(find.byTooltip('删除记录'));
    await tap(find.text('取消'));
    await tap(find.text('bookSource'));
    await tap(find.byType(TextField));
    expect(find.text(url), findsNothing);
    await tap(find.text('取消'));
  });

  testWidgets('书源、订阅源、替换、TXT 和字典菜单沿用导入图标的 28×24 尺寸', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('import-menus-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const colors = {'text': 0xff212121, 'accent': 0xff015cff, 'primary': 0xff2438cf, 'background': 0xfff6f7fb};
    for (var page = 0; page < 5; page++) {
      await tester.pumpWidget(MaterialApp(key: ValueKey(page), home: ReaderTheme(config: colors, child: page < 3
          ? LibraryRules(library: db, initialTab: page, colors: colors, importRules: (_, _) async {}, help: (_) async {})
          : LibrarySources(library: db, manage: true, read: (_) async {}, colors: colors,
              importJson: (_, {expected}) async {},
              rssHome: page == 4 ? (rules: () {}, importLink: (String _) async {}) : null))));
      await waitUntil(tester, () => find.text('全选（0/0）').evaluate().isNotEmpty);
      expect(tester.getCenter(find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.more_vert))).dx, 298);
      expect(tester.getCenter(find.byTooltip(page == 1 || page == 2 ? '新建' : '分组')).dx, 256);
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pumpAndSettle();
      for (final option in ['本地导入', '网络导入', '二维码导入']) {
        final item = find.widgetWithText(PopupMenuItem<String>, option);
        expect(tester.getSize(find.descendant(of: item, matching: find.byType(ImageIcon))), const Size(28, 24));
        expect(tester.getTopLeft(find.text(option)).dx, 168);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  test('选中所选区间使用当前显示顺序并保留已选快照', () {
    final rows = [for (final key in ['b', 'a', 'c', 'd']) {'key': key, 'original': {'name': key}}];
    final selected = <String, Map>{};
    selectSourceInterval(rows, selected);
    expect(selected, isEmpty);
    selected.addAll({'c': {'name': '旧名'}, 'b': {'name': 'b'}});
    selectSourceInterval(rows, selected);
    expect(selected.keys, unorderedEquals(['b', 'a', 'c']));
    expect(selected['c']!['name'], '旧名');
  });

  test('中文排序同状态按名称升序，域名分组按更新时间倒序并保留 IP', () {
    final rows = [
      {'bookSourceUrl': 'https://a.test.com.cn', 'bookSourceName': '中', 'enabled': 1, 'lastUpdateTime': 1},
      {'bookSourceUrl': 'https://b.test.com.cn', 'bookSourceName': '阿', 'enabled': 1, 'lastUpdateTime': 2},
      {'bookSourceUrl': 'https://192.0.2.1', 'bookSourceName': '风', 'enabled': 0},
      {'bookSourceUrl': 'file://local', 'bookSourceName': '云', 'enabled': 0},
    ];
    final domains = <String, String>{};
    List<Map> pick(String sort, {bool reverse = false, bool host = false}) =>
        managedSources(rows, rss: false, sort: sort, reverse: reverse, query: '', byHost: host, domains: domains);
    expect(pick('name').map((row) => row['bookSourceName']), ['阿', '风', '云', '中']);
    expect(pick('enabled', reverse: true), [rows[2], rows[3], rows[1], rows[0]]);
    expect(pick('manual', host: true), [rows[2], rows[1], rows[0], rows[3]]);
    expect(domains.values, ['test.com.cn', 'test.com.cn', '192.0.2.1', '#']);
  });

  test('书源管理按状态和分组筛选，反序不修改原顺序', () {
    final rows = [
      {'bookSourceUrl': 'https://b.org', 'bookSourceGroup': '北,南', 'enabled': 1,
        'lastUpdateTime': 2, 'respondTime': 8, 'enabledExplore': 0},
      {'bookSourceUrl': 'https://a.org', 'enabled': 0, 'lastUpdateTime': 4,
        'respondTime': 5, 'enabledExplore': 1, 'loginUrl': 'https://a.org/login'},
    ];
    List<Map> pick({String? filter, String sort = 'manual', bool reverse = false, String query = '', bool host = false}) =>
        managedSources(rows, rss: false, sort: sort, reverse: reverse, query: query, filter: filter, byHost: host);
    expect(pick(query: 'group:北'), [rows.first]);
    expect(pick(filter: 'enabled'), [rows.first]);
    for (final key in ['need_login', 'no_group', 'disabled', 'enabled_explore']) {
      expect(pick(filter: key), [rows.last]);
    }
    expect(pick(sort: 'updated'), rows.reversed);
    expect(pick(sort: 'response', reverse: true), rows);
    expect(pick(host: true), rows.reversed);
    expect(rows.first['bookSourceUrl'], 'https://b.org');
  });


  for (final rss in [false, true]) {
    test('管理筛选同时查备注和未分组标签，不把空字段或字段拼接当成可检索文字 rss=$rss', () {
      final name = rss ? 'sourceName' : 'bookSourceName';
      final comment = rss ? 'sourceComment' : 'bookSourceComment';
      final url = rss ? 'sourceUrl' : 'bookSourceUrl';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      final rows = [
        {name: 'A', url: 'url', comment: '测试Review', group: '北,未分组'},
        {name: 'B', url: 'b', group: '北'},
        {name: 'C', url: 'c'},
      ];
      List<Map> pick(String query, {String? filter}) =>
          managedSources(rows, rss: rss, sort: 'manual', reverse: false, query: query, filter: filter);
      expect(pick('review'), [rows.first]);
      expect(pick('', filter: 'no_group'), [rows.first, rows.last]);
      expect(pick('null'), isEmpty);
      expect(pick('A url'), isEmpty);
    });
  }

  test('发现分类保留标题、重名、换行样式，规则、变量或版本变化时重新计算', () async {
    final cache = ExploreCategoriesCache();
    const url = 'https://example.org';
    const source = {
      'bookSourceUrl': url, 'lastUpdateTime': 7, #variable: '热门',
      'exploreUrl': '@js:source.getVariable() + "::/hot&&说明\\n热门::/more"',
    };
    final items = await cache.load(source);
    expect(items, [
      {'title': '热门', 'url': '/hot'},
      {'title': '说明', 'url': null},
      {'title': '热门', 'url': '/more'},
    ]);
    expect(await cache.load(source), same(items));
    final changed = await cache.load({...source, #variable: '新书'});
    expect(changed.first['title'], '新书');
    final fresh = await cache.load({...source, #variable: '新书', 'lastUpdateTime': 8});
    expect(identical(fresh, changed), isFalse);
    cache.remove(url);
    expect(identical(await cache.load(source), items), isFalse);
    final styles = await cache.load({
      ...source,
      'exploreUrl': '[{"title":"说明","style":{"layout_wrapBefore":true,"layout_flexGrow":2}},'
          '{"title":"更多","url":"/next","style":{"layout_flexBasisPercent":0.5}},'
          '{"title":"更多","url":"/last","style":{"layout_flexGrow":-1,"layout_flexBasisPercent":2}}]',
    });
    expect(styles, [
      {'title': '说明', 'url': null, 'wrap': true, 'grow': 2},
      {'title': '更多', 'url': '/next', 'wrap': false, 'basis': .5},
      {'title': '更多', 'url': '/last', 'wrap': false},
    ]);
  });

  testWidgets('独立发现页按当前书源显示登录、刷新分类、指定搜索、置顶和确认删除', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('explore-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const first = 'https://a.invalid', second = 'https://b.invalid';
    await tester.runAsync(() => db.importSources(false, false, [
      {'bookSourceUrl': first, 'bookSourceName': '甲源', 'exploreUrl': '热门::/hot', 'searchUrl': '/search'},
      {'bookSourceUrl': second, 'bookSourceName': '乙源', 'loginUrl': '/login', 'searchUrl': '/search',
        'exploreUrl': '@js:(source.getVariable() || "新书") + "::/new&&说明"'},
    ]));
    final key = GlobalKey<ExploreListState>();
    String? searchSource;
    await tester.pumpWidget(MaterialApp(home: LibrarySources(
      library: db, read: (_) async {}, importJson: (_, {expected}) async {}, exploreKey: key,
      searchSource: (url) async => searchSource = url,
      colors: const {'text': 0xff000000, 'accent': 0xff0000ff, 'secondary': 0xff666666,
          'primary': 0xff222222, 'background': 0xffffffff},
    )));
    Future<void> visible(String name) async {
      await waitUntil(tester, () => find.text(name).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
    }
    Future<void> menu(String name, String action) async {
      await visible(name);
      await tester.longPress(find.text(name));
      await visible('置顶');
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(name == '乙源' ? 6 : 5));
      expect(find.text('登录'), name == '乙源' ? findsOneWidget : findsNothing);
      await tester.tap(find.text(action));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    await visible('乙源');
    await tester.tap(find.text('乙源'));
    await visible('新书');
    await tester.tap(find.text('说明'));
    expect(find.text('乙源'), findsOneWidget);
    await tester.runAsync(() => db.saveVariable(second, '', '刷新结果'));
    await menu('乙源', '刷新');
    await visible('刷新结果');
    key.currentState!.compress();
    await tester.pumpAndSettle();
    expect(find.text('刷新结果'), findsNothing);
    await menu('乙源', '搜索');
    expect(searchSource, second);
    await menu('乙源', '置顶');
    await waitUntil(tester, () => tester.getCenter(find.text('乙源')).dy < tester.getCenter(find.text('甲源')).dy);
    for (final choice in ['否', '是']) {
      await menu('甲源', '删除');
      await visible('是否确认删除？\n甲源');
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    await waitUntil(tester, () => find.text('甲源').evaluate().isEmpty);
    expect((await tester.runAsync(() => db.allSources(false)))!.single['bookSourceUrl'], second);
  });

  testWidgets('替换净化按分组筛选，拖动只改变可见规则顺序', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('rules-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    await tester.runAsync(() => db.importRules('replaceRule', [
      for (final name in ['甲', '乙', '丙']) {'name': name, 'pattern': name, if (name != '乙') 'group': '正文'},
    ]));
    await tester.pumpWidget(MaterialApp(home: LibraryRules(
      library: db, initialTab: 0, importRules: (_, _) async {}, help: (_) async {},
      colors: const {'text': 0xff000000, 'accent': 0xff0000ff, 'primary': 0xff222222, 'background': 0xffffffff},
    )));
    await waitUntil(tester, () => find.text('甲 (正文)').evaluate().isNotEmpty);
    Future<void> group(String name, String count) async {
      await tester.tap(find.byTooltip('分组'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await waitUntil(tester, () => find.text(count).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
    }
    await group('未分组', '全选（0/1）');
    expect(find.text('乙'), findsOneWidget);
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    await group('正文', '全选（0/2）');
    expect(find.text('乙'), findsNothing);
    await tester.tap(find.text('甲 (正文)'));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(find.text('甲 (正文)')));
    await tester.pump(const Duration(milliseconds: 650));
    await drag.moveBy(const Offset(0, 5));
    await tester.pump();
    await drag.moveBy(const Offset(0, 38));
    await tester.pumpAndSettle();
    await drag.up();
    // Let the drop animation finish before observing the persisted list.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await waitUntil(tester, () => find.text('丙 (正文)').evaluate().isNotEmpty &&
        tester.getCenter(find.text('丙 (正文)')).dy < tester.getCenter(find.text('甲 (正文)')).dy);
    final rows = await tester.runAsync(db.replacements);
    expect(rows!.map((r) => r['name']), ['丙', '乙', '甲']);
    await tester.tap(find.byTooltip('分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分组管理'));
    await waitUntil(tester, () => find.byKey(const ValueKey('正文')).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('确认'), findsNothing);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('正文')), matching: find.text('编辑')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '段落');
    await tester.tap(find.text('确定'));
    await waitUntil(tester, () => find.byKey(const ValueKey('段落')).evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await waitUntil(tester, () => find.text('全选（0/0）').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('group:正文'), findsOneWidget);
    await group('段落', '全选（1/2）');
    expect(find.text('丙 (段落)'), findsOneWidget);
    expect(find.text('甲 (段落)'), findsOneWidget);
    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用所选'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await waitUntil(tester, () => find.byType(Switch).evaluate().length == 2 &&
        !tester.widget<Switch>(find.byType(Switch).last).value);
    final updated = (await tester.runAsync(db.replacements))!;
    expect(updated.map((r) => r['name']), ['丙', '乙', '甲']);
    expect(updated.map((r) => r['isEnabled']), [true, true, false]);
    await tester.enterText(find.byType(TextField), '');
    await waitUntil(tester, () => find.text('全选（2/3）').evaluate().isNotEmpty);
  });

  testWidgets('书源管理按发布时间和同域名排序，切换后操作仍校验本地修订，输入状态名称可筛选', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('manage-time-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const first = 'https://a.example.org', second = 'https://b.example.org';
    await tester.runAsync(() => db.reviewSources(false, [
      [null, {'bookSourceUrl': first, 'bookSourceName': '旧版', 'lastUpdateTime': 40}],
      [null, {'bookSourceUrl': second, 'bookSourceName': '新版', 'lastUpdateTime': 70}],
    ]));
    const colors = {'text': 0xff000000, 'accent': 0xff0000ff, 'primary': 0xff2435c8, 'background': 0xfff6f7fb};
    await tester.pumpWidget(MaterialApp(initialRoute: '/sources', routes: {
      '/': (_) => const SizedBox.shrink(),
      '/sources': (_) => ReaderTheme(config: colors, child: LibrarySources(
        library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {}, colors: colors,
      )),
    }));
    await waitUntil(tester, () => find.text('旧版').evaluate().isNotEmpty);
    final search = tester.getRect(find.byType(ReaderSearchField));
    expect([search.left, search.width], [56, 128]);
    expect(tester.getCenter(find.byTooltip('排序')).dx, 208);
    expect(tester.getCenter(find.byTooltip('分组')).dx, 256);
    expect(tester.getCenter(find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.more_vert))).dx, 298);
    bool newerFirst() => tester.getCenter(find.text('新版')).dy < tester.getCenter(find.text('旧版')).dy;
    Future<void> menu(String tip, String option) async {
      await tester.tap(find.byTooltip(tip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(newerFirst(), isFalse);
    await menu('排序', '更新时间排序');
    await waitUntil(tester, newerFirst);
    await menu('排序', '反序');
    await waitUntil(tester, () => !newerFirst());
    await menu('更多选项', '按域名分组显示');
    await waitUntil(tester, newerFirst);
    expect(find.text('example.org'), findsOneWidget);
    await menu('排序', '手动排序');
    await waitUntil(tester, () => find.text('example.org').evaluate().isNotEmpty && newerFirst());
    await tester.tap(find.byType(Switch).first);
    await waitUntil(tester, () => !tester.widget<Switch>(find.byType(Switch).first).value);
    await tester.enterText(find.byType(TextField), '已禁用');
    await waitUntil(tester, () => find.text('旧版').evaluate().isEmpty);
    expect(find.text('新版'), findsOneWidget);
    await tester.runAsync(() async {
      final raw = await db.source(false, second);
      expect(raw['enabled'], 0);
      expect(raw['lastUpdateTime'], isNot(70));
      expect(await db.importVersions('bookSource', [raw]), [70]);
      expect((await db.source(false, first))['enabled'], 1);
    });
  });

  for (final rss in [false, true]) {
    testWidgets('管理行菜单按来源、配置和排序显示，书源可限定搜索，返回先清筛选 rss=$rss', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('source-menu-')))!;
      addTearDown(() => root.delete(recursive: true));
      final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
      addTearDown(db.close);
      const first = 'https://first.invalid', second = 'https://second.invalid';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
      await tester.runAsync(() => db.importSources(rss, false, [
        {key: first, name: '甲源'},
        {key: second, name: '乙源', 'loginUrl': '/login', 'searchUrl': '/query',
          'exploreUrl': '推荐::/books', 'enabledExplore': true},
      ]));
      const colors = {'text': 0xff212121, 'accent': 0xff015cff, 'primary': 0xff2438cf, 'background': 0xfff6f7fb};
      String? scope;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ReaderTheme(
          config: colors, child: LibrarySources(
            library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {},
            searchSource: (url) async => scope = url, colors: colors,
            rssHome: rss ? (rules: () {}, importLink: (String _) async {}) : null,
          ),
        ))), child: const Text('管理'),
      )))));
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      Finder more(String url) => find.descendant(of: find.byKey(ValueKey(url)), matching: find.byTooltip('更多菜单'));
      List<String> options() => tester.widgetList<Text>(
          find.descendant(of: find.byType(PopupMenuItem<String>), matching: find.byType(Text)))
          .map((e) => e.data!).toList();
      await tester.tap(find.text('管理'));
      await waitUntil(tester, () => more(second).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tap(more(first));
      expect(options(), rss ? ['置顶', '置底', '删除'] : ['置顶', '置底', '搜索', '调试', '删除']);
      await back();
      await tap(more(second));
      expect(options(), rss ? ['置顶', '置底', '删除'] : ['置顶', '置底', '登录', '搜索', '调试', '删除', '禁用发现']);
      if (rss) {
        await back();
      } else {
        await tap(find.text('搜索'));
        await waitUntil(tester, () => scope != null);
        expect(scope, second);
        await tap(more(second));
        await tap(find.text('禁用发现'));
        await waitUntil(tester, () => find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == '发现已禁用').evaluate().isNotEmpty);
        await tap(find.byTooltip('排序'));
        await tap(find.text('名称排序'));
        await waitUntil(tester, () => !tester.widget<ReorderableDelayedDragStartListener>(find.byKey(const ValueKey(second))).enabled);
        await tap(more(second));
        expect(options(), ['登录', '搜索', '调试', '删除', '启用发现']);
        await back();
      }
      await tester.longPress(more(first));
      await waitUntil(tester, () => find.text('编辑 JSON').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await back();
      await tester.enterText(find.byType(TextField), '甲源');
      await waitUntil(tester, () => more(second).evaluate().isEmpty);
      await back();
      if (!rss) {
        await waitUntil(tester, () => more(second).evaluate().isNotEmpty);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
        await tester.enterText(find.byType(TextField), '乙源');
        await waitUntil(tester, () => more(first).evaluate().isEmpty);
        await tap(find.byType(BackButton));
        await waitUntil(tester, () => more(first).evaluate().isNotEmpty);
        await back();
      }
      expect(find.text('管理'), findsOneWidget);
    });
  }

  testWidgets('书源管理支持全选、反选和长按拖动，切换名称排序后禁用拖动', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('drag-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    await tester.runAsync(() => db.importSources(false, false, [
      for (final name in ['甲', '乙', '丙']) {'bookSourceUrl': name, 'bookSourceName': name},
    ]));
    await tester.pumpWidget(MaterialApp(home: LibrarySources(
      library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {},
      colors: const {'text': 0xff000000, 'accent': 0xff0000ff, 'primary': 0xff222222, 'background': 0xffffffff},
    )));
    await waitUntil(tester, () => find.text('甲').evaluate().isNotEmpty);
    await tester.tap(find.text('全选（0/3）'));
    await tester.pumpAndSettle();
    expect(find.text('取消全选（3/3）'), findsOneWidget);
    await tester.tap(find.text('反选'));
    await tester.pumpAndSettle();
    expect(find.text('全选（0/3）'), findsOneWidget);
    double y(String name) => tester.getCenter(find.text(name)).dy;
    final gesture = await tester.startGesture(tester.getCenter(find.text('甲')));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveBy(const Offset(0, 5));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 45));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    await waitUntil(tester, () => y('甲') > y('乙'));
    expect((await tester.runAsync(() => db.allSources(false)))!.first['bookSourceName'], '乙');
    Future<void> menu(Finder button, String label) async {
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    await menu(find.byTooltip('排序'), '反序');
    await waitUntil(tester, () => y('乙') > y('丙'));
    final more = find.descendant(of: find.byKey(const ValueKey('乙')), matching: find.byTooltip('更多菜单'));
    await menu(more, '置顶');
    await waitUntil(tester, () => y('乙') < y('丙'));
    expect((await tester.runAsync(() => db.allSources(false)))!.last['bookSourceName'], '乙');
    await menu(more, '置底');
    await waitUntil(tester, () => y('乙') > y('甲'));
    expect((await tester.runAsync(() => db.allSources(false)))!.first['bookSourceName'], '乙');
    await menu(find.byTooltip('排序'), '反序');
    await waitUntil(tester, () => y('乙') < y('丙'));
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('名称排序'));
    await tester.pumpAndSettle();
    await waitUntil(tester, () => y('丙') < y('乙'));
    expect(tester.widget<ReorderableDelayedDragStartListener>(find.byKey(const ValueKey('甲'))).enabled, isFalse);
  });

  for (final rss in [false, true]) {
    testWidgets('筛选隐藏的勾选不会被全选、反选、分组和删除改动，返回后继续可用 rss=$rss', (tester) async {
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('visible-sources-')))!;
      addTearDown(() => root.delete(recursive: true));
      final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
      addTearDown(db.close);
      final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      final rows = [
        {key: 'https://a.invalid', name: '甲', group: 'Alpha'},
        {key: 'https://b.invalid', name: '乙'},
        {key: 'https://c.invalid', name: '丙'},
      ];
      await tester.runAsync(() => db.importSources(rss, false, rows));
      const colors = {'text': 0xff212121, 'accent': 0xff015cff, 'primary': 0xff2438cf, 'background': 0xfff6f7fb};
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: colors, child: LibrarySources(
        library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {}, colors: colors,
        rssHome: rss ? (rules: () {}, importLink: (String _) async {}) : null,
      ))));
      Future<void> ready(String label) async {
        await waitUntil(tester, () => find.text(label).evaluate().isNotEmpty);
        await tester.pumpAndSettle();
      }
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      await ready('全选（0/3）');
      await tap(find.text('甲 (Alpha)'));
      await tester.enterText(find.byType(TextField), '乙');
      await ready('全选（0/1）');
      await tap(find.text('全选（0/1）'));
      await tap(find.text('反选'));
      expect(find.text('全选（0/1）'), findsOneWidget);
      await tap(find.descendant(of: find.byKey(ValueKey(rows[1][key]!)), matching: find.text('乙')));
      await tap(find.byTooltip('批量操作'));
      await tap(find.text('添加分组'));
      await waitUntil(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      final input = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(input, 'alp');
      await tester.pumpAndSettle();
      await tap(find.text('Alpha'));
      await tap(find.text('确定'));
      await ready('乙 (Alpha)');
      expect(find.text('取消全选（1/1）'), findsOneWidget);
      await tap(find.byTooltip('批量操作'));
      await tap(find.text('禁用所选'));
      await waitUntil(tester, () => !tester.widget<Switch>(find.byType(Switch)).value);
      expect(find.text('取消全选（1/1）'), findsOneWidget);
      await tap(find.byTooltip('分组'));
      await tap(find.text('分组管理'));
      await ready('Alpha');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('取消全选（1/1）'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '乙');
      final more = find.descendant(of: find.byKey(ValueKey(rows[1][key]!)), matching: find.byTooltip('更多菜单'));
      await tap(more);
      await tap(find.widgetWithText(PopupMenuItem<String>, '删除'));
      await ready('是否确认删除？\n乙');
      expect(find.text('提醒'), findsOneWidget);
      await tap(find.text('否'));
      expect(find.text('取消全选（1/1）'), findsOneWidget);
      await tap(find.text('删除'));
      expect(find.text('是否确认删除？'), findsOneWidget);
      await tap(find.text('是'));
      await ready('全选（0/0）');
      await tester.runAsync(() => db.importSources(rss, false, [rows[1]]));
      await ready('全选（0/1）');
      await tester.enterText(find.byType(TextField), '');
      await ready('全选（1/3）');
      final first = find.byKey(ValueKey(rows[0][key]!));
      expect(tester.widget<Checkbox>(find.descendant(of: first, matching: find.byType(Checkbox))).value, isTrue);
      final saved = (await tester.runAsync(() => db.source(rss, rows[0][key]!)))!;
      expect(saved[group], 'Alpha');
      expect(saved['enabled'], 1);
    });

    testWidgets('group editing writes the selected source table and keeps other labels rss=$rss', (tester) async {
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('groups-')))!;
      addTearDown(() => root.delete(recursive: true));
      final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
      addTearDown(db.close);
      final table = rss ? 'rssSources' : 'book_sources';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      final name = rss ? 'sourceName' : 'bookSourceName';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      await tester.runAsync(() => db.importSources(rss, false, [
        {key: 'a', name: 'A', group: '旧组，雪😀'}, {key: 'b', name: 'B'},
      ]));
      const colors = {'text': 0xff212121, 'accent': 0xff015cff, 'primary': 0xff2438cf, 'background': 0xfff6f7fb};
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showSourceGroups(context, db, table, colors), child: const Text('管理'),
      )))));
      await tester.tap(find.text('管理'));
      await tester.pumpAndSettle();
      Future<void> wait(String label) async {
        for (var i = 0; i < 100 && find.text(label).evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump();
        }
        expect(find.text(label), findsOneWidget);
      }
      Future<void> edit(Finder button, String value) async {
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), value);
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        await wait(value);
      }
      await wait('雪😀');
      expect(find.text('分组管理'), findsOneWidget);
      expect(find.text('确认'), rss ? findsOneWidget : findsNothing);
      expect(tester.getSize(find.byType(SourceGroupsPanel)), const Size(720, 540));
      Finder action(String label, String caption) => find.descendant(
        of: find.byKey(ValueKey(label)), matching: find.text(caption),
      );
      await edit(action('旧组', '编辑'), '新组');
      await edit(find.byTooltip('添加分组'), '未分组项目');
      await tester.tap(action('雪😀', '删除'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 100 && find.text('雪😀').evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text('雪😀'), findsNothing);
      expect((await tester.runAsync(() => db.source(rss, 'a')))![group], '新组');
      expect((await tester.runAsync(() => db.source(rss, 'b')))![group], '未分组项目');
      await tester.tap(action('未分组项目', '编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '');
      await tester.tap(find.text('确定'));
      await waitUntil(tester, () => find.text('未分组项目').evaluate().isEmpty);
      expect((await tester.runAsync(() => db.source(rss, 'b')))![group], '');
      if (rss) {
        await tester.tap(find.text('确认'));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.byType(SourceGroupsPanel), findsNothing);
    });
  }
}
