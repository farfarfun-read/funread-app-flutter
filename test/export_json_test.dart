import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/direct_link.dart';
import 'package:funread_app_flutter/library_home.dart' show exportBookshelf, exportUsedBookSources;
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/reader_theme.dart';
import 'package:funread_app_flutter/share_json.dart';
import 'package:funread_app_flutter/slide_selection.dart';
import 'package:funread_app_flutter/source_session.dart';
import 'package:funread_app_flutter/source_share.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Storage extends PathProviderPlatform {
  _Storage(this.directory);

  final Directory directory;

  @override
  Future<String?> getExternalStoragePath() async => directory.path;
}

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};

Future<void> _wait(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, findsOneWidget);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  const channel = MethodChannel('flutter_file_dialog');
  const tree = 'content://example.invalid/tree/primary%3ADownload%2Fbooks';
  const path = '$tree/document/primary%3ADownload%2Fbooks%2F%E4%B9%A6%20%231.json';
  final writes = <Map>[], clipboard = <String>[];
  var cancel = false;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    writes.clear();
    clipboard.clear();
    cancel = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickDirectory') return cancel ? null : tree;
      expect(call.method, 'saveFileToDirectory');
      writes.add(call.arguments as Map);
      return '/tree/primary:Download/books/document/primary:Download/books/书 #1.json';
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call.arguments['text']);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  Future<void> export(WidgetTester tester) async {
    await _tap(tester, find.byTooltip('批量操作'));
    await _tap(tester, find.text('导出所选'));
    await _wait(tester, find.text('导出'));
    final choices = ['上传 URL', '系统文件夹选择器', '自带文件夹选择器', '手动输入'];
    final positions = [for (final name in choices) tester.getCenter(find.text(name)).dy];
    expect(positions, orderedEquals([...positions]..sort()));
    await _tap(tester, find.text('系统文件夹选择器'));
    if (cancel) {
      expect(writes, isEmpty);
      expect(clipboard, isEmpty);
      expect(find.text('导出成功'), findsNothing);
      return;
    }
    await _wait(tester, find.text('导出成功'));
    expect(writes.single, containsPair('directory', tree));
    expect(writes.single, containsPair('mimeType', 'application/json'));
    expect(writes.single, containsPair('replace', false));
    expect(tester.widget<TextFormField>(find.byType(TextFormField)).initialValue, path);
    expect(clipboard, isEmpty);
    await _tap(tester, find.text('确认'));
    expect(clipboard, [path]);
  }

  Future<Library> library(WidgetTester tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('source-export-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    return db;
  }

  test('批量导出沿用编辑器字段顺序和转义，忽略未知字段及运行时数据', () {
    for (final rss in [false, true]) {
      final item = {
        (rss ? 'sourceName' : 'bookSourceName'): '书\u2028名\u2029',
        (rss ? 'sourceUrl' : 'bookSourceUrl'): 'https://example.invalid',
        'variable': 'private', 'cookie': 'private', '#revision': 'private', #session: 'private',
        'enabled': 1,
        if (rss) 'ruleContent': 'article' else 'ruleSearch': '{"bookList":"article","name":4,"login":"private"}',
      };
      final text = utf8.decode(sourceExportJson([item]));
      expect(text, isNot(contains('private')));
      expect(text, contains(r'书\u2028名\u2029'));
      expect(text, startsWith(rss ? '[\n  {\n    "sourceUrl"' : '[\n  {\n    "bookSourceUrl"'));
      final row = (jsonDecode(text) as List).single;
      expect(row, jsonDecode(sourceEditorText(item, rss)));
      expect(row['enabled'], isTrue);
      if (!rss) expect(row['ruleSearch'], {'bookList': 'article', 'name': '4'});
    }
  });

  testWidgets('按域名分组时少量导出按显示顺序，达到 30% 时按原排序，跳过隐藏项', (tester) async {
    final db = await library(tester);
    await tester.runAsync(() => db.reviewSources(false, [
      for (var i = 0; i < 11; i++)
        [null, {'bookSourceUrl': 'https://example.invalid/site$i', 'bookSourceName': i == 10 ? '隐藏' : '来源$i',
          'lastUpdateTime': 10 + i, 'customOrder': i}],
    ]));
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibrarySources(
      library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {}, colors: _colors,
    ))));
    await _wait(tester, find.text('全选（0/11）'));
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, find.text('按域名分组显示'));
    await _wait(tester, find.text('example.invalid'));
    await _wait(tester, find.text('隐藏'));
    await _tap(tester, find.text('隐藏'));
    await tester.enterText(find.byType(TextField), '来源');
    await _wait(tester, find.text('全选（0/10）'));
    await _tap(tester, find.text('来源9'));
    await _tap(tester, find.text('来源8'));
    Future<List<String>> names() async {
      writes.clear();
      clipboard.clear();
      await export(tester);
      return (jsonDecode(utf8.decode(writes.single['data'])) as List).map<String>((row) => row['bookSourceName']).toList();
    }
    expect(await names(), ['来源9', '来源8']);
    await _tap(tester, find.text('来源7'));
    expect(await names(), ['来源7', '来源8', '来源9']);
    await _tap(tester, find.byTooltip('排序'));
    await _tap(tester, find.text('反序'));
    await _wait(tester, find.byWidgetPredicate((w) => w is SlideSelectionList && w.enabled));
    await _wait(tester, find.text('全选（3/10）'));
    expect(await names(), ['来源9', '来源8', '来源7']);
  });

  testWidgets('校验未启用的 FirstSite 保留勾选，随后导出仅含这条书源的最新分组和响应时间', (tester) async {
    final db = await library(tester);
    await tester.runAsync(() => db.reviewSources(false, [
      for (final name in ['FirstSite', 'SecondSite'])
        [null, {'bookSourceName': name, 'bookSourceUrl': 'https://$name.example.invalid', 'enabled': false}],
    ]));
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibrarySources(
      library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {}, colors: _colors,
    ))));
    await _wait(tester, find.text('FirstSite'));
    await _tap(tester, find.text('FirstSite'));
    await _tap(tester, find.byTooltip('批量操作'));
    await _tap(tester, find.text('校验所选'));
    await tester.tap(find.text('确认'));
    await _wait(tester, find.text('FirstSite (搜索链接规则为空)'));
    expect(find.textContaining('校验成功'), findsOneWidget);
    expect(find.text('全选（1/2）'), findsOneWidget);
    await export(tester);
    expect(writes.single['fileName'], 'bookSource.json');
    final book = (jsonDecode(utf8.decode(writes.single['data'])) as List).single;
    expect(book['bookSourceName'], 'FirstSite');
    expect(book['bookSourceUrl'].toLowerCase(), 'https://firstsite.example.invalid');
    expect(book['enabled'], isFalse);
    expect(book['bookSourceGroup'], '搜索链接规则为空');
    expect(book['respondTime'], greaterThanOrEqualTo(0));
    final stored = await tester.runAsync(() => db.source(false, book['bookSourceUrl']));
    expect(book['respondTime'], stored!['respondTime']);
  });

  for (final rss in [false, true]) {
    testWidgets('本地导入提供系统和自带文件选择器，取消不提交，选择文件保留导入类型 rss=$rss', (tester) async {
      final db = await library(tester);
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('source-import-')))!;
      addTearDown(() => root.delete(recursive: true));
      final provider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Storage(root);
      addTearDown(() => PathProviderPlatform.instance = provider);
      final fileName = rss ? '订阅.txt' : '书源.JSON';
      final document = jsonEncode([{
        if (rss) ...{'sourceName': '测试', 'sourceUrl': 'https://example.invalid'}
        else ...{'bookSourceName': '测试', 'bookSourceUrl': 'https://example.invalid'},
      }]);
      final file = File('${root.path}/$fileName');
      await tester.runAsync(() async {
        await file.writeAsString(document);
        await File('${root.path}/不可用.bin').writeAsString('[]');
        await Link('${root.path}/链接.json').create(file.path);
      });
      const selector = MethodChannel('plugins.flutter.io/file_selector');
      final messenger = tester.binding.defaultBinaryMessenger;
      var opens = 0;
      messenger.setMockMethodCallHandler(selector, (call) async {
        expect(call.method, 'openFile');
        expect(call.arguments['multiple'], isFalse);
        final group = call.arguments['acceptedTypeGroups'].single;
        expect(group['extensions'], ['txt', 'json', 'zip']);
        expect(group['mimeTypes'], ['text/*']);
        opens++;
        if (opens == 1) return null;
        if (opens == 2) throw PlatformException(code: 'ActivityNotFoundException');
        return [file.path];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(selector, null));
      final imports = <(String, String?)>[];
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibrarySources(
        library: db, manage: true, read: (_) async {}, colors: _colors,
        importJson: (text, {expected}) async => imports.add((text, expected)),
        rssHome: rss ? (rules: () {}, importLink: (String _) async {}) : null,
      ))));
      await _wait(tester, find.text('全选（0/0）'));
      final system = find.text('系统文件选择器'), app = find.text('自带文件选择器');
      Future<void> choose(Finder mode) async {
        await _tap(tester, find.byTooltip('更多选项'));
        await _tap(tester, find.text('本地导入'));
        expect(find.text('选择文件'), findsOneWidget);
        expect(tester.getCenter(system).dy, lessThan(tester.getCenter(app).dy));
        await tester.tap(mode);
        await tester.pump();
      }
      await choose(system);
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(find.text('选择文件'), findsNothing);
      await choose(system);
      await _wait(tester, find.text(fileName));
      expect(opens, 2);
      expect(find.text('链接.json'), findsNothing);
      await _tap(tester, find.text(fileName));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(fileName), findsNothing);
      expect(imports, isEmpty);
      await choose(app);
      await _wait(tester, find.text(fileName));
      await _tap(tester, find.text(fileName));
      await _tap(tester, find.text('不可用.bin'));
      await tester.tap(find.text('确定'));
      for (final n in [1, 2]) {
        if (n == 2) await choose(system);
        for (var i = 0; i < 100 && imports.length < n; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        expect(imports, List.filled(n, (document, rss ? 'sources' : 'bookSource')));
      }
      expect(opens, 3);
    });

    testWidgets('书源、订阅源按当前显示顺序导出所选，不携带会话、变量和本机版本 rss=$rss', (tester) async {
      final db = await library(tester);
      final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
      const first = 'https://0.invalid';
      await tester.runAsync(() async {
        await db.reviewSources(rss, [
          for (final (i, label) in ['甲源', '乙源', '丙源', '隐藏'].indexed)
            [null, {name: label, key: 'https://$i.invalid', 'customOrder': i, 'lastUpdateTime': 80 + i,
              'enabledCookieJar': true, if (!rss) 'ruleSearch': {'name': 'h1'}}],
        ]);
        final snapshot = await db.source(rss, first);
        expect(snapshot['lastUpdateTime'], isNot(80));
        await db.saveVariable(first, '', 'private-variable');
        await saveSession(snapshot, 'sid=private-session');
      });
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibrarySources(
        library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {}, colors: _colors,
        rssHome: rss ? (rules: () {}, importLink: (String _) async {}) : null,
      ))));
      await _wait(tester, find.text('全选（0/4）'));
      await tester.enterText(find.byType(TextField), '源');
      await _wait(tester, find.text('全选（0/3）'));
      await _tap(tester, find.text('丙源'));
      await _tap(tester, find.text('甲源'));
      cancel = true;
      await export(tester);
      expect(find.text('全选（2/3）'), findsOneWidget);
      cancel = false;
      await export(tester);
      expect(writes.single['fileName'], rss ? 'exportRssSource.json' : 'bookSource.json');
      final text = utf8.decode(writes.single['data']);
      expect(text, isNot(contains('private-')));
      expect(text, isNot(contains('#')));
      final rows = (jsonDecode(text) as List).cast<Map>();
      expect(rows.map((item) => item[name]), ['甲源', '丙源']);
      expect(rows.map((item) => item['lastUpdateTime']), [80, 82]);
      expect(rows.first['enabledCookieJar'], isTrue);
      if (!rss) expect(rows.first['ruleSearch'], containsPair('name', 'h1'));
    });
  }

  for (final (tab, name) in ['exportReplaceRule.json', 'exportTxtTocRule.json', 'exportDictRule.json'].indexed) {
    testWidgets('规则导出 $name 只包含勾选项并保留原生字段', (tester) async {
      final db = await library(tester);
      final entry = (await tester.runAsync(() async {
        if (tab == 1) {
          await db.seedToc();
          return (await db.rules('txtTocRules')).first;
        }
        await db.importRules(tab == 0 ? 'replaceRule' : 'dictRule', [
          for (final n in ['甲', '乙']) {
            'name': n, if (tab == 0) 'pattern': n else ...{'urlRule': 'https://fixture.invalid/$n', 'showRule': 'body'},
          },
        ]);
        return {'name': '甲'};
      }))!;
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibraryRules(
        library: db, initialTab: tab, importRules: (_, _) async {}, help: (_) async {}, colors: _colors,
      ))));
      final label = find.text(entry['name']);
      await _wait(tester, label);
      await _tap(tester, label);
      await export(tester);
      expect(writes.single['fileName'], name);
      final item = (jsonDecode(utf8.decode(writes.single['data'])) as List).single;
      expect(item['name'], entry['name']);
      expect(item[['pattern', 'rule', 'showRule'][tab]], ['甲', entry['rule'], 'body'][tab]);
    });
  }

  for (final all in [false, true]) {
    testWidgets('书单只导出当前分组或勾选书籍，保持显示顺序、简介和隐私边界 all=$all', (tester) async {
      const books = [
        {'name': '甲', 'author': '林', 'bookUrl': 'file:///private/book.txt', 'origin': 'loc_book',
          'customIntro': '', 'intro': '原简介', 'variable': 'private-variable', 'durChapterPos': 200},
        {'name': '隐藏', 'author': '周', 'bookUrl': 'hidden', 'intro': '隐藏简介'},
        {'name': '乙', 'bookUrl': 'online', 'origin': 'https://example.invalid', 'customIntro': '个人简介',
          'intro': '网页简介', 'downloadUrls': 'https://example.invalid/file?token=private'},
      ];
      var accepted = false;
      String? message;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
        onPressed: () => exportBookshelf(context, _colors, all ? books : [books.last], (text) async {
          message = text;
          return accepted;
        }, order: all ? ['online', 'missing', 'file:///private/book.txt'] : null),
        child: const Text('导出书单'),
      ))));
      await _tap(tester, find.text('导出书单'));
      expect(message, contains(all ? '2 本' : '1 本'));
      expect(find.text('上传 URL'), findsNothing);
      accepted = true;
      await _tap(tester, find.text('导出书单'));
      await _tap(tester, find.text('系统文件夹选择器'));
      await _wait(tester, find.text('导出成功'));
      expect(writes.single['fileName'], 'bookshelf.json');
      final text = utf8.decode(writes.single['data']);
      expect(text, startsWith('[\n  {'));
      expect(jsonDecode(text), [
        {'name': '乙', 'author': '', 'intro': '个人简介'},
        if (all) {'name': '甲', 'author': '林', 'intro': '原简介'},
      ]);
      await _tap(tester, find.text('确认'));
      expect(clipboard, [path]);
    });
  }

  testWidgets('导出书架全部已用来源先确认请求头，按来源去重且保留发布时间', (tester) async {
    final db = await library(tester);
    const origin = 'https://used.invalid';
    await tester.runAsync(() async {
      await db.reviewSources(false, [
        [null, {'bookSourceUrl': origin, 'bookSourceName': '使用中', 'lastUpdateTime': 70, 'enabledCookieJar': true,
          'header': '{"User-Agent":"reader-fixture"}', 'ruleContent': {'content': 'body'}}],
        [null, {'bookSourceUrl': 'https://unused.invalid', 'bookSourceName': '未使用'}],
      ]);
      final snapshot = await db.source(false, origin);
      expect(snapshot['lastUpdateTime'], isNot(70));
      for (final n in [1, 2]) {
        await db.onlineBook({
          'bookUrl': '$origin/book/$n', 'origin': origin, 'name': '来信$n', 'author': '林舟', 'tocUrl': '$origin/toc/$n',
        }, [
          {'url': '$origin/chapter/$n', 'title': '甲', 'volume': false, 'vip': false, 'pay': false},
        ], snapshot['lastUpdateTime']);
      }
      await db.saveVariable(origin, '', 'private-variable');
      await saveSession(snapshot, 'sid=private-session');
    });
    var accepted = false, cancelled = false;
    final messages = <String>[];
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () async {
        await exportUsedBookSources(context, _colors, db, (message) async {
          messages.add(message);
          return accepted;
        });
        if (!accepted) cancelled = true;
      }, child: const Text('导出书源'),
    ))));
    await _tap(tester, find.text('导出书源'));
    for (var i = 0; i < 100 && !cancelled; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(cancelled, isTrue);
    expect(messages.single, contains('1 个书源'));
    expect(messages.single, contains('请求头'));
    expect(find.text('上传 URL'), findsNothing);
    expect(writes, isEmpty);
    accepted = true;
    await _tap(tester, find.text('导出书源'));
    await _wait(tester, find.text('上传 URL'));
    await _tap(tester, find.text('系统文件夹选择器'));
    await _wait(tester, find.text('导出成功'));
    expect(writes.single['fileName'], 'bookSource.json');
    final text = utf8.decode(writes.single['data']);
    expect(text, startsWith('[\n  {'));
    expect(text, isNot(contains('private-')));
    final row = (jsonDecode(text) as List).single as Map;
    expect(row['bookSourceUrl'], origin);
    expect(row['lastUpdateTime'], 70);
    expect(row['ruleContent'], containsPair('content', 'body'));
    expect(row['header'], contains('reader-fixture'));
    expect(row.values, isNot(contains(null)));
    await _tap(tester, find.text('确认'));
    expect(clipboard, [path]);
  });

  for (final manual in [false, true]) {
    testWidgets('本地导出复制可重用的文件地址，返回关闭成功框不改剪贴板 manual=$manual', (tester) async {
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('json export-')))!;
      addTearDown(() => root.delete(recursive: true));
      final provider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Storage(root);
      addTearDown(() => PathProviderPlatform.instance = provider);
      final target = File('${root.path}/bookSource.json');
      final data = utf8.encode('[{"bookSourceName":"甲书源"}]');
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
        onPressed: () => exportJson(context, _colors, 'bookSource.json', data), child: const Text('打开'),
      ))));
      await _tap(tester, find.text('打开'));
      await tester.tap(find.text(manual ? '手动输入' : '自带文件夹选择器'));
      await _wait(tester, find.text(manual ? '手动输入' : 'root'));
      if (manual) await tester.enterText(find.byType(TextField), root.path);
      await tester.tap(find.text('确定'));
      await _wait(tester, find.text('导出成功'));
      expect(tester.widget<TextFormField>(find.byType(TextFormField)).initialValue, target.uri.toString());
      expect(await tester.runAsync(target.readAsBytes), data);
      expect(writes, isEmpty);
      if (manual) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(clipboard, isEmpty);
      } else {
        await _tap(tester, find.text('确认'));
        expect(clipboard, [target.uri.toString()]);
      }
    });
  }

  testWidgets('上传预览移除敏感字段，取消上传保留本地文件和剪贴板', (tester) async {
    await DirectLinkRule.fromJson({
      'uploadUrl': 'https://upload.invalid/save,{"body":{"file":"fileRequest"}}',
      'downloadUrlRule': r'$.url', 'summary': '回归测试',
    }).save();
    final data = utf8.encode(jsonEncode([{
      'bookSourceUrl': 'https://fixture.invalid', 'bookSourceName': '甲源',
      'header': {'Authorization': 'private-header', 'User-Agent': 'reader-fixture'}, 'variable': 'private-variable',
    }]));
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => exportJson(context, _colors, 'bookSource.json', data), child: const Text('打开'),
    ))));
    await _tap(tester, find.text('打开'));
    await _tap(tester, find.text('上传 URL'));
    await _wait(tester, find.text('确认上传'));
    await _tap(tester, find.text('查看上传内容'));
    expect(find.textContaining('reader-fixture'), findsOneWidget);
    expect(find.textContaining('private-'), findsNothing);
    await _tap(tester, find.text('确认'));
    await _tap(tester, find.text('取消'));
    expect(find.text('导出成功'), findsNothing);
    expect(utf8.decode(data), contains('private-variable'));
    expect(writes, isEmpty);
    expect(clipboard, isEmpty);
  });
}
