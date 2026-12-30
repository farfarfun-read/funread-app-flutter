import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_book_info.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/library_offline.dart';

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('书单可逐级读取网址，先确认站点，取消、循环、过深、无效凭据均不继续访问', () async {
    final steps = <String>[];
    const first = 'https://first.invalid/path?private=one';
    const second = 'https://second.invalid/file';
    Future<bool> allow(String origin) async {
      steps.add('confirm $origin');
      return true;
    }
    Future<String> fetch(String url) async {
      steps.add('get $url');
      return url == first ? ' $second\n' : '[{"name":"风雨"}]';
    }
    expect((await readShelfList(first, allow, fetch: fetch))!.single['name'], '风雨');
    expect(steps, ['confirm https://first.invalid', 'get $first', 'confirm https://second.invalid', 'get $second']);
    steps.clear();
    expect(await readShelfList(first, (host) async => !host.contains('second'), fetch: fetch), isNull);
    expect(steps, ['get $first']);
    steps.clear();
    await expectLater(readShelfList(first, allow, fetch: (_) async => '$first#again'), throwsFormatException);
    expect(steps, ['confirm https://first.invalid']);
    steps.clear();
    await expectLater(readShelfList(first, allow, fetch: (url) async => '${url}a'), throwsFormatException);
    expect(steps, hasLength(6));
    steps.clear();
    for (final input in ['https://private@first.invalid/s', '[invalid', 'file:///data/file', '{}']) {
      await expectLater(readShelfList(input, allow, fetch: fetch), throwsFormatException);
    }
    expect(steps, isEmpty);
  });

  group('本机书架回放', () {
    late Library db;
    late String origin;
    late List<Map> sources;
    final opened = <String>[], closed = <String>[];
    final headers = <String?>[];
    late Completer<void> ready;
    var waiting = false;
    var brokenDirectory = false;
    setUp(() async {
      opened.clear();
      closed.clear();
      headers.clear();
      ready = Completer<void>();
      waiting = false;
      brokenDirectory = false;
      FlutterSecureStorage.setMockInitialValues({});
      final overrides = HttpOverrides.current;
      HttpOverrides.global = _Loopback();
      addTearDown(() => HttpOverrides.global = overrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      origin = 'http://127.0.0.1:${server.port}';
      server.listen((request) async {
        final response = request.response;
        final path = request.uri.path;
        final name = request.uri.queryParameters['q'] ?? '';
        opened.add('$path$name');
        headers.add(request.headers.value('Accept-Language'));
        if (opened.length == 2) ready.complete();
        if (waiting) {
          final socket = await response.detachSocket(writeHeaders: false);
          socket.listen((_) {}, onDone: () {
            closed.add(name);
            socket.destroy();
          });
          return;
        }
        response.headers.contentType = ContentType.html;
        if (path == '/first' || path == '/second') {
          if (name == '失败') {
            response.statusCode = 404;
          } else {
            final author = name == '山河' && path == '/first' ? '同名' : '林舟';
            response.write('<li><a href="/wrong">$name</a><b>另一位</b></li>'
                '<li><a href="/book/$name">$name</a><b>$author</b><i>第二章</i></li>');
          }
        } else if (path.startsWith('/book/')) {
          response.write('<h1>风雨</h1><b>林舟</b><p>详情简介</p><em>小说</em><a href="/toc">目录</a>');
        } else if (path == '/toc') {
          if (brokenDirectory) {
            response.statusCode = 503;
          } else {
            response.write('<a href="/one">第一章</a><a href="/two">第二章</a>');
          }
        } else {
          response.statusCode = 404;
        }
        await response.close();
      });
      final root = await Directory.systemTemp.createTemp('fr-shelf-');
      addTearDown(() => root.delete(recursive: true));
      db = await Library.open(root.path, 'zh_CN');
      addTearDown(db.close);
      db.threadCount = 2;
      await db.importSources(false, false, [
        for (final route in ['first', 'second']) {
          'bookSourceUrl': route == 'first' ? origin : '$origin/second',
          'bookSourceName': route, 'customOrder': route == 'first' ? 0 : 1,
          'bookUrlPattern': r'http://localhost:\d+/book/.+',
          'searchUrl': '/$route?q={{key}}', 'header': '{"Accept-Language":"local-test"}',
          'ruleSearch': {'bookList': 'li', 'name': 'a@text', 'author': 'b@text',
            'bookUrl': 'a@href', 'lastChapter': 'i@text'},
          'ruleBookInfo': {'name': 'h1@text', 'author': 'b@text', 'tocUrl': 'a@href',
            'intro': 'p@text', 'kind': 'em@text'},
          'ruleToc': {'chapterList': 'a', 'chapterName': 'text', 'chapterUrl': 'href'},
          'ruleContent': {'content': 'p@text'},
        },
      ]);
      sources = await db.allSources(false);
    });

    test('按来源顺序精确匹配，单本失败继续，入架保留分组和更新提示，首次打开才加载目录', () async {
      await db.saveGroup(null, '书单', -1, true, null);
      final groups = await db.groups(all: true);
      final group = groups.singleWhere((row) => row['groupName'] == '书单')['groupId'];
      final batch = ShelfImport();
      await batch.run(db, {('风雨', '林舟'), ('失败', '林舟'), ('山河', '林舟')}, sources,
          group: group, groups: groups);
      expect(opened, unorderedEquals(['/first风雨', '/first失败', '/second失败', '/first山河', '/second山河']));
      expect(opened.indexOf('/first山河'), lessThan(opened.indexOf('/second山河')));
      expect(batch.added, 2);
      expect(batch.ungrouped, 0);
      expect((await db.books()), hasLength(2));
      expect((await db.named('山河', '林舟'))!['origin'], '$origin/second');
      final book = (await db.named('风雨', '林舟'))!;
      expect(book['group'], group);
      expect(book['latestChapterTitle'], '第二章');
      expect(book['totalChapterNum'], 0);
      expect(book['origin'], origin);
      expect(await db.hasDirectory(book['bookUrl']), isFalse);
      expect((await openReader(db, 'text', book['bookUrl']))['count'], 2);
      final updated = (await db.book(book['bookUrl']))!;
      expect(updated['intro'], '详情简介');
      expect(updated['kind'], '小说');
      expect(updated['group'], group);
      expect(opened[5], startsWith('/book/'));
      expect(opened.last, '/toc');
      await openReader(db, 'text', book['bookUrl']);
      expect(opened, hasLength(7));
    });

    test('按网址新增只取详情，已有网址不重复下载，同名同作者换源保留阅读位置', () async {
      final first = '$origin/book/1', second = '$origin/book/2';
      final counts = <int>[];
      final batch = ShelfImport();
      await batch.addUrls(db, [first, first], progress: counts.add,
          switchBook: (_, _) async => fail('已有网址不能重复换源'));
      expect(opened, ['/book/1']);
      expect(headers, ['local-test']);
      expect(batch.added, 1);
      expect(batch.existing, 1);
      expect(counts, [1]);
      final current = (await db.book(first))!;
      expect(current['totalChapterNum'], 0);
      await openReader(db, 'text', first);
      expect(opened, ['/book/1', '/toc']);
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.progress((await db.book(first))!, (await db.directory(first)).last, 5, now);
      await batch.addUrls(db, [second], progress: counts.add, switchBook: (old, next) async {
        expect(old['bookUrl'], first);
        expect(next.book['bookUrl'], second);
        expect(next.chapters, hasLength(2));
        await db.switchOnline(old, next.book, next.chapters, next.source['lastUpdateTime']);
        return true;
      });
      expect(batch.changed, 1);
      expect(opened, ['/book/1', '/toc', '/book/2', '/toc']);
      expect(await db.book(first), isNull);
      final changed = (await db.book(second))!;
      expect(changed['durChapterIndex'], 1);
      expect(changed['durChapterPos'], 5);
      expect(changed['durChapterTime'], now);
      expect(counts, [1, 3]);
    });

    test('跨站书籍网址只按规则匹配，拒绝嵌入凭据且不附带原站请求头', () async {
      final url = origin.replaceFirst('127.0.0.1', 'localhost');
      final batch = ShelfImport();
      await batch.addUrls(db, ['http://private@localhost/book/2', '$url/book/3'], progress: (_) {},
          switchBook: (_, _) async => fail('空书架不应换源'));
      expect(opened, ['/book/3']);
      expect(headers, [null]);
      expect(batch.failed, 1);
      expect(batch.added, 1);
      expect((await db.books()).single['bookUrl'], '$url/book/3');
      await openReader(db, 'text', '$url/book/3');
      expect(opened, ['/book/3', '/toc']);
      expect(headers, [null, null]);
    });

    Future<Map> seed() async {
      final url = '$origin/book/4';
      await db.addShelfBook(sources.first, {
        'bookUrl': url, 'name': '风雨', 'origin': origin, 'author': '林舟', 'intro': '搜索简介',
      });
      return (await db.book(url))!;
    }

    Future<void> showInfo(WidgetTester tester, Map book) async {
      await tester.pumpWidget(MaterialApp(home: LibraryBookInfo(
        library: db, saved: book, matches: const [], loadCover: (_) => null,
        colors: const {
          'primary': 0xff000000, 'background': 0xffffffff, 'bottom': 0xffffffff,
          'text': 0xff333333, 'secondary': 0xff666666, 'summary': 0xff666666, 'accent': 0xff006622,
        },
        cover: (_, {background = false}) => const SizedBox.expand(), search: (_) async {}, editOrigin: (_) async {},
        read: (_, {chapter, position, keepPreview, changed}) async {}, pickGroups: (_) async => null,
        pickSource: (_) async => null, savedAction: (_, _) async => null,
      )));
    }

    Future<void> waitFor(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(done(), isTrue, reason: '$opened $closed ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}');
    }

    testWidgets('书架详情补全失败保留搜索资料，重试成功显示新简介和章节', (tester) async {
      final book = (await tester.runAsync(seed))!;
      brokenDirectory = true;
      await showInfo(tester, book);
      final retry = find.textContaining('重试');
      await waitFor(tester, () => retry.evaluate().isNotEmpty);
      final saved = (await tester.runAsync(() => db.book(book['bookUrl'])))!;
      expect(saved['intro'], '搜索简介');
      expect(saved['tocUrl'], '');
      expect(saved['totalChapterNum'], 0);
      await tester.runAsync(() => db.saveBookVariable(saved, '重试前更新'));
      brokenDirectory = false;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await waitFor(tester, () => find.textContaining('详情简介').evaluate().isNotEmpty);
      expect(retry, findsNothing);
      expect(opened, ['/book/4', '/toc', '/book/4', '/toc']);
      final current = (await tester.runAsync(() => db.book(book['bookUrl'])))!;
      expect(current['intro'], '详情简介');
      expect(current['totalChapterNum'], 2);
      expect(current['durChapterTitle'], '第一章');
      expect(current['variable'], contains('重试前更新'));
    });

    testWidgets('关闭书架详情会断开请求，不再拉目录或改写资料', (tester) async {
      final book = (await tester.runAsync(seed))!;
      waiting = true;
      await showInfo(tester, book);
      await waitFor(tester, () => opened.isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      await waitFor(tester, () => closed.isNotEmpty);
      expect(opened, ['/book/4']);
      expect(await tester.runAsync(() => db.book(book['bookUrl'])), book);
    });

    testWidgets('详情重试采用已在其他入口填好的目录，不重复网络请求', (tester) async {
      final book = (await tester.runAsync(seed))!;
      brokenDirectory = true;
      await showInfo(tester, book);
      final retry = find.textContaining('重试');
      await waitFor(tester, () => retry.evaluate().isNotEmpty);
      brokenDirectory = false;
      await tester.runAsync(() => updateOnlineDirectory(db, book));
      final before = List.of(opened);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await waitFor(tester, () => find.textContaining('详情简介').evaluate().isNotEmpty);
      expect(retry, findsNothing);
      expect(opened, before);
    });

    test('导入后用户编辑变量，旧的详情请求不会覆盖变量或新增目录', () async {
      final book = await seed();
      await db.saveBookVariable(book, '用户输入');
      await expectLater(updateOnlineDirectory(db, book), throwsFormatException);
      final saved = (await db.book(book['bookUrl']))!;
      expect(saved['variable'], contains('用户输入'));
      expect(saved['intro'], '搜索简介');
      expect(await db.hasDirectory(book['bookUrl']), isFalse);
      await updateOnlineDirectory(db, saved, auto: true);
      final fresh = (await db.book(book['bookUrl']))!;
      expect(fresh['variable'], contains('用户输入'));
      expect(fresh['intro'], '详情简介');
      expect(await db.hasDirectory(book['bookUrl']), isTrue);
    });

    for (final byUrl in [true, false]) {
      test('${byUrl ? '添加网址' : '导入书单'}接受首次详情规则指定的倒序，刷新时保留用户改回的正序', () async {
        await db.importSources(false, true, [{
          ...sources.first,
          'ruleBookInfo': {
            'name': '@js:book.setReverseToc(true); "风雨"', 'author': 'b@text', 'tocUrl': 'a@href',
          },
        }]);
        final batch = ShelfImport();
        if (byUrl) {
          await batch.addUrls(db, ['$origin/book/6'], progress: (_) {},
              switchBook: (_, _) async => fail('空书架不应换源'));
        } else {
          await batch.run(db, {('风雨', '林舟')}, await db.allSources(false));
        }
        expect(batch.added, 1);
        final url = (await db.books()).single['bookUrl'];
        await openReader(db, 'text', url);
        final entries = await db.directory(url);
        expect(entries.map((row) => row['title']), ['第二章', '第一章']);
        await db.reverseToc((await db.book(url))!, 0, entries.first['url'], false);
        await updateOnlineDirectory(db, (await db.book(url))!);
        expect((await db.directory(url)).map((row) => row['title']), ['第一章', '第二章']);
      });
    }

    test('线程数限制同时匹配的书名，停止会断开两个等待中的请求并跳过下一本和备用源', () async {
      waiting = true;
      final batch = ShelfImport();
      addTearDown(batch.stop);
      final run = batch.run(db, {('风雨', '林舟'), ('山河', '林舟'), ('后续', '林舟')}, sources);
      await ready.future.timeout(const Duration(seconds: 5));
      batch.stop();
      await run.timeout(const Duration(seconds: 3));
      for (var i = 0; i < 100 && closed.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(opened, unorderedEquals(['/first风雨', '/first山河']));
      expect(closed, unorderedEquals(['风雨', '山河']));
      expect(await db.books(), isEmpty);
      expect(batch.added, 0);
    });
  });
}
