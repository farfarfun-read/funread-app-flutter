import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/change_source.dart';
import 'package:funread_app_flutter/library_backup.dart' show androidConfig, androidPreferences, portableSettings;

class _Books extends Fake implements Library {
  final requests = <String>[];
  final sourceActions = <String>[];
  final cleared = <String>[];
  final orders = <String, int>{};
  Completer<Map>? pending;
  int revision = 1;
  String secondUrl = 'origin1';

  @override
  Future<List<Map>> allSources(bool rss) async => [
    for (final i in [0, 1, 2]) {
      'bookSourceName': '书源$i', 'bookSourceUrl': i == 1 ? secondUrl : 'origin$i',
      'bookSourceGroup': i == 0 ? '小说' : '散文', 'customOrder': orders['origin$i'] ?? i,
      'lastUpdateTime': revision, 'searchUrl': '搜索',
      'enabled': i == 2 || sourceActions.contains('删除origin$i') || sourceActions.contains('禁用origin$i') ? 0 : 1,
    },
  ];

  @override
  Future<Map?> findSource(bool rss, String key) async =>
      (await allSources(rss)).where((row) => row['bookSourceUrl'] == key).firstOrNull;

  @override
  Future<Map> source(bool rss, String key) async =>
      (await allSources(rss)).singleWhere((row) => row['bookSourceUrl'] == key);

  @override
  Future<List<Map>> candidates(String name) async => [
    for (final i in [0, 1, 2]) {
      'name': name, 'author': i == 0 ? '林舟' : '南山',
      'bookUrl': 'book$i', 'origin': 'origin$i', 'latestChapterTitle': i == 1 ? '第二章 秋雨' : '第一章 早春',
      if (i == 0) 'chapterWordCountText': '[1] 早春\n字数：300',
    },
  ];

  @override
  Future<void> clearCandidates(List<Map> rows) async {
    cleared.addAll(rows.map((row) => row['bookUrl'] as String));
  }

  @override
  int sourceWorkers(int count) => count;

  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async {
    requests.add(row['bookSourceUrl']);
    if (pending != null) return pending!.future;
    throw const FormatException('详情暂不可用');
  }

  @override
  Future<void> changeSources(bool rss, List<Map> rows, String action, {String? group}) async {
    final String origin = rows.single['bookSourceUrl'];
    sourceActions.add('$action$origin');
    if (action == '置顶') orders[origin] = -1;
    if (action == '置底') orders[origin] = 3;
  }
}

void main() {
  test('换源选项和分组与旧版备份互通，过滤书籍评分和单个站点地址', () {
    const options = {
      'checkAuthor': true, 'loadToc': false, 'loadInfo': true, 'loadWords': true,
      'group': '古典&仙侠', 'searchScope': ['古典&仙侠', '历史'],
    };
    final xml = androidConfig({'changeSource': {...options, 'scores': {'private': 1}}});
    expect(xml, contains('changeSourceLoadWordCount'));
    expect(xml, isNot(contains('private')));
    expect(androidPreferences(xml)['changeSource'], options);
    expect(androidPreferences('<map><string name="searchScope">站点::https://site/?key=private</string></map>'),
        isNot(contains('changeSource')));
    expect(portableSettings({'changeSource': {'searchScope': 'https://site', 'scores': {}, 'loadToc': 1}}), isEmpty);
  });

  for (final type in [64, 264, 776]) {
    testWidgets('更换书籍类型需确认，取消保留原选项和书源 type=$type', (tester) async {
      final db = _Books();
      await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
        library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0', 'type': type,
          if (type & 256 != 0) 'origin': 'loc_book'},
      )));
      await tester.pumpAndSettle();
      for (final choice in ['取消', '确定']) {
        await tester.tap(find.text('书源1'));
        await tester.pumpAndSettle();
        expect(find.text('书籍类型不一样'), findsOneWidget);
        expect(find.text('是否确认换源'), findsOneWidget);
        expect(db.requests, isEmpty);
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
        expect(find.text('书源0'), findsOneWidget);
        expect(find.text('书源1'), findsOneWidget);
      }
      expect(db.requests, ['origin1']);
    });
  }

  testWidgets('长按候选执行置顶置底与禁用，取消编辑不搜索，保存后只重搜修改的书源', (tester) async {
    final db = _Books();
    var saved = false;
    await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
      library: db, settings: const {}, save: (_) async {}, manage: () async {},
      edit: (id) async {
        expect(id, 'origin1');
        if (saved) db.revision++;
        return null;
      },
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
    )));
    await tester.pumpAndSettle();
    Future<void> action(String title) async {
      await tester.longPress(find.text('书源1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    await action('置顶');
    expect(tester.getTopLeft(find.text('书源1')).dy, lessThan(tester.getTopLeft(find.text('书源0')).dy));
    await action('置底');
    expect(tester.getTopLeft(find.text('书源1')).dy, greaterThan(tester.getTopLeft(find.text('书源0')).dy));
    await action('编辑源');
    expect(db.requests, isEmpty);
    saved = true;
    await action('编辑源');
    expect(db.requests, ['origin1']);
    await tester.longPress(find.text('书源0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用源'));
    await tester.pumpAndSettle();
    expect(find.text('书源0'), findsNothing);
    expect(db.sourceActions, ['置顶origin1', '置底origin1', '禁用origin0']);
  });

  testWidgets('编辑候选更换网址后丢弃旧结果，按新网址重搜并显示本地化进度', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: AppLabels(
      labels: const {'change_source_progress': r'Result %1$d, Progress %2$d / %3$d: %4$s'},
      child: ChangeSourceResults(
        library: db, settings: const {}, save: (_) async {}, manage: () async {},
        edit: (id) async {
          expect(id, 'origin1');
          return db.secondUrl = 'changed';
        },
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
      ),
    )));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('书源1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑源'));
    await tester.pumpAndSettle();
    expect(db.requests, ['changed']);
    expect(find.text('Result 1, Progress 1 / 1: 书源1'), findsOneWidget);
    expect(find.text('书源0'), findsOneWidget);
    expect(find.text('书源1'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('换源分组子菜单贴屏幕边，首层菜单和删除确认遮罩限在对话框内', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Dialog(insetPadding: const EdgeInsets.all(16),
      child: ChangeSourceResults(
        library: _Books(), settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
      ),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    final group = find.widgetWithText(PopupMenuItem<String>, '分组');
    expect(tester.getTopRight(group).dx, 304);
    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(tester.getTopRight(group).dx, 320);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('书源1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除源'));
    await tester.pumpAndSettle();
    final scrim = find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0x99000000));
    expect(tester.getRect(scrim), tester.getRect(find.byType(ChangeSourceResults)));
    expect(tester.widgetList<ModalBarrier>(find.byType(ModalBarrier)).last.color?.a ?? 0, 0);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(scrim, findsNothing);
    expect(find.text('书源1'), findsOneWidget);
  });

  testWidgets('单章编辑返回后重搜全部候选', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
      library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
      chapter: const {'title': '序章', 'index': 0},
    )));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('书源1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑源'));
    await tester.pumpAndSettle();
    expect(db.requests, ['origin0', 'origin1']);
  });

  for (final action in ['禁用源', '删除源']) {
    testWidgets('$action 只移除目标来源，保留其他来源和刷新进度', (tester) async {
      final db = _Books();
      await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
        library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刷新列表'));
      await tester.pumpAndSettle();
      expect(find.textContaining('当前进度 2 / 2'), findsOneWidget);
      await tester.longPress(find.text('书源1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      if (action == '删除源') {
        await tester.tap(find.text('是'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('结果 1, 当前进度 2 / 2'), findsOneWidget);
      expect(find.text('书源0'), findsOneWidget);
      expect(find.text('书源1'), findsNothing);
      expect(db.requests, ['origin0', 'origin1']);
    });
  }

  for (final (type, single) in [(8, false), (64, false), (8, true)]) {
    testWidgets('删除当前源后只尝试同类型的候选，失败后仍可手选（类型 $type，单章 $single）', (tester) async {
      final db = _Books();
      await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
        library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0', 'type': type},
        chapter: single ? const {'title': '序章', 'index': 0} : null,
      )));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('书源0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('是'));
      await tester.pumpAndSettle();
      expect(db.sourceActions, ['删除origin0']);
      expect(db.requests, type == 8 ? ['origin1'] : isEmpty);
      expect(find.textContaining('没有有效源'), findsOneWidget);
      expect(find.text('书源1'), findsOneWidget);
    });
  }

  for (final single in [false, true]) {
    testWidgets('目录还在加载时返回只取消加载，迟到结果不关闭换源弹窗（单章 $single）', (tester) async {
      final db = _Books()..pending = Completer<Map>();
      await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
        library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
        chapter: single ? const {'title': '序章', 'index': 0} : null,
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('书源1'));
      await tester.pump();
      expect(single ? find.bySemanticsLabel('收起目录') : find.text('加载目录'), findsOneWidget);
      await tester.binding.handlePopRoute();
      db.pending!.completeError(const FormatException('迟到的响应'));
      await tester.pumpAndSettle();
      expect(find.text('书源1'), findsOneWidget);
      expect(find.textContaining('迟到的响应'), findsNothing);
      expect(find.text('加载目录'), findsNothing);
      expect(find.bySemanticsLabel('收起目录'), findsNothing);
    });
  }

  testWidgets('加载字数只补缺失的候选，刷新列表才重新加载所有可见结果', (tester) async {
    final db = _Books();
    await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
      library: db, settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
    )));
    await tester.pumpAndSettle();
    for (final action in ['加载字数', '刷新列表']) {
      db.requests.clear();
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(db.requests, action == '加载字数' ? ['origin1'] : ['origin0', 'origin1']);
      expect(find.textContaining('字数：300'), findsOneWidget);
      await tester.longPress(find.text('书源1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('置底'));
      await tester.pumpAndSettle();
      expect(find.textContaining(action == '加载字数' ? '当前进度 1 / 1' : '当前进度 2 / 2'), findsOneWidget);
    }
  });

  testWidgets('窄屏换源保留已载入的字数，筛选输入框始终在工具栏内', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(288, 560);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final db = _Books();
    Map settings = {'loadWords': true};
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: ChangeSourceResults(
      library: db, settings: settings, save: (options) async => settings = options,
      manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff2534c5, 'background': 0xfff6f7fb, 'text': 0xff212121, 'secondary': 0xff737373},
      book: const {'name': '山中来信314', 'author': '林舟', 'bookUrl': 'book0'},
    )));
    await tester.pumpAndSettle();
    Finder vote(String url, int score) => find.byKey(ValueKey<(dynamic, int)>((url, score)));
    Finder icon(String url, int score) => find.descendant(of: vote(url, score), matching: find.byType(Image));
    expect(tester.getTopLeft(find.text('山中来信314')).dy, 4);
    expect(tester.getTopLeft(find.text('林舟').first).dy, 34);
    expect(tester.getSize(icon('book0', 1)).height, 20);
    expect(tester.getSize(icon('book1', -1)).height, 15);
    await tester.tap(vote('book0', 1));
    await tester.pumpAndSettle();
    expect(vote('book0', -1), findsNothing);
    expect(tester.getSize(icon('book0', 1)), const Size.square(20));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    final checked = find.byIcon(Icons.check_box);
    expect(tester.getSize(checked), const Size.square(24));
    expect(tester.widget<Icon>(find.byIcon(Icons.check_box_outline_blank).first).color, Colors.black54);
    expect(tester.getCenter(checked).dx, 288 - 32);
    await tester.tap(find.text('加载字数'));
    await tester.pumpAndSettle();
    expect(settings['loadWords'], isFalse);
    expect(find.textContaining('字数：300'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.getTopLeft(find.byType(EditableText)).dx, 32);
    expect(tester.getCenter(find.byType(EditableText)).dy, closeTo(kToolbarHeight / 2, 1));
    expect(tester.widget<TextField>(find.byType(TextField)).cursorColor, Colors.white);
    await tester.enterText(find.byType(TextField), '秋雨');
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byType(EditableText)).dy, closeTo(kToolbarHeight / 2, 1));
    expect(find.text('书源0'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byTooltip('清除查询'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('书源0'), findsOneWidget);
    expect(find.textContaining('字数：300'), findsNothing);
    await tester.tap(find.byTooltip('清除查询'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('山中来信314'), findsOneWidget);
    expect(db.requests, isEmpty);
  });

  testWidgets('赞、取消和踩立即更新候选顺序', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
      library: _Books(), settings: const {}, save: (_) async {}, manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
    )));
    await tester.pumpAndSettle();
    for (final (book, score, first) in [('book1', 1, 1), ('book1', 1, 0), ('book0', -1, 1), ('book0', -1, 0)]) {
      await tester.tap(find.byKey(ValueKey<(dynamic, int)>((book, score))));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('书源$first')).dy, lessThan(tester.getTopLeft(find.text('书源${1 - first}')).dy));
    }
  });

  testWidgets('换源评分保存失败时撤回图标并提示', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChangeSourceResults(
      library: _Books(), settings: const {}, save: (_) async => throw const FormatException('评分未保存'),
      manage: () async {}, edit: (_) async => null,
      colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
      book: const {'name': '山中来信', 'author': '林舟', 'bookUrl': 'book0'},
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<(dynamic, int)>(('book0', 1))));
    await tester.pumpAndSettle();
    expect(find.textContaining('评分未保存'), findsOneWidget);
    expect(find.byKey(const ValueKey<(dynamic, int)>(('book0', -1))), findsOneWidget);
  });

  for (final chapter in [false, true]) {
    testWidgets('换源使用已有结果，支持评分、筛选、分组、删除取消及停止请求（单章 $chapter）', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = _Books();
      Map options = {'loadWords': true};
      await tester.pumpWidget(MaterialApp(home: ChangeSourceResults(
        library: db, settings: options,
        save: (value) async => options = value,
        manage: () async {}, edit: (_) async => null,
        colors: const {'primary': 0xff111111, 'background': 0xffffffff, 'text': 0xff111111, 'secondary': 0xff666666},
        book: const {'name': '山中来信', 'author': '作者：林舟', 'bookUrl': 'book0', 'originName': '当前书库'},
        chapter: chapter ? const {'title': '序章', 'index': 0} : null,
      )));
      await tester.pumpAndSettle();
      expect(find.text(chapter ? '序章' : '山中来信'), findsOneWidget);
      expect(find.text('林舟'), chapter ? findsOneWidget : findsNWidgets(2));
      expect(find.text('书源2'), findsNothing);
      expect(find.textContaining('字数：300'), findsOneWidget);
      expect(db.requests, isEmpty);
      for (final action in ['校验作者', '加载详情页', '加载目录', '校验作者']) {
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        expect(tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
            .map((entry) => entry.value), ['manage', 'refreshList', 'checkAuthor', 'loadWords', 'loadInfo', 'loadToc', 'group', 'close']);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(find.text('书源0'), findsOneWidget);
        expect(find.text('书源1'), options['checkAuthor'] == true ? findsNothing : findsOneWidget);
        expect(db.requests, isEmpty);
      }
      expect(options, containsPair('loadInfo', true));
      expect(options, containsPair('loadToc', true));
      expect(options, containsPair('checkAuthor', false));
      await tester.tap(find.text('书源0'));
      await tester.pumpAndSettle();
      expect(db.requests, chapter ? ['origin0'] : isEmpty);
      await tester.tap(find.text('书源1'));
      await tester.pumpAndSettle();
      expect(db.requests.last, 'origin1');
      expect(find.textContaining('详情暂不可用'), findsWidgets);
      expect(find.bySemanticsLabel('赞'), findsWidgets);
      Finder vote(int value) => find.byKey(ValueKey<(dynamic, int)>(('book0', value)));
      final like = vote(1);
      await tester.tap(like);
      await tester.tap(like);
      await tester.pumpAndSettle();
      expect(options['scores'], isEmpty);
      for (final score in [1, 0, -1]) {
        await tester.tap(vote(score < 0 ? -1 : 1));
        await tester.pumpAndSettle();
        expect(options['scores']['origin0']?['["山中来信","林舟"]'] ?? 0, score);
      }
      expect(portableSettings({'changeSource': options})['changeSource'], isNot(contains('scores')));
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('刷新'), findsNothing);
      expect(find.byTooltip('更多'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).textInputAction, TextInputAction.search);
      await tester.enterText(find.byType(TextField), '秋雨');
      await tester.pumpAndSettle();
      expect(find.text('书源0'), findsNothing);
      expect(find.text('书源1'), findsOneWidget);
      await tester.tap(find.byTooltip('清除查询'));
      await tester.pumpAndSettle();
      expect(find.text('书源0'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      await tester.tap(find.byTooltip('清除查询'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('刷新'), findsOneWidget);
      await tester.longPress(find.text('书源1'));
      await tester.pumpAndSettle();
      expect(find.text('置顶'), findsOneWidget);
      expect(tester.getSize(find.widgetWithText(PopupMenuItem<String>, '置顶')).width, 196);
      expect(tester.getTopLeft(find.text('置顶')).dx, 16);
      await tester.tap(find.text('删除源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('否'));
      await tester.pumpAndSettle();
      expect(db.sourceActions, isEmpty);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分组'));
      await tester.pumpAndSettle();
      expect(find.text('分组'), findsOneWidget);
      expect(tester.getTopLeft(find.text('散文')).dy, lessThan(tester.getTopLeft(find.text('小说')).dy));
      await tester.tap(find.text('散文'));
      await tester.pumpAndSettle();
      expect(options['group'], '散文');
      expect(find.text('书源0'), findsNothing);
      db.pending = Completer<Map>();
      await tester.tap(find.byTooltip('刷新'));
      await tester.pump();
      expect(db.requests.last, 'origin1');
      expect(find.text('书源1'), findsNothing);
      await tester.tap(find.byTooltip('停止'));
      db.pending!.complete({});
      await tester.pumpAndSettle();
      expect(db.cleared, ['book1']);
      expect(find.text('书源1'), findsNothing);
      expect(find.byTooltip('刷新'), findsOneWidget);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('分组').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('小说'));
      await tester.pumpAndSettle();
      expect(find.text('书源0'), findsOneWidget);
      await tester.longPress(find.text('书源0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('是'));
      await tester.pumpAndSettle();
      expect(db.sourceActions, ['删除origin0']);
      expect(find.text('书源0'), findsNothing);
    });
  }
}
