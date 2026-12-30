import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/book_search.dart' show searchChapterMatches;
import 'package:funread_app_flutter/library_manga.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/library_reader.dart';
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/manga_pages.dart';
import 'package:funread_app_flutter/reader_actions.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:funread_app_flutter/reading_settings.dart';

// The library dispatches SQLite work to real isolates outside the widget test clock.
Future<void> _waitFor(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 200 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, findsWidgets);
}

Future<Library> _library(WidgetTester tester, [String? path]) async {
  if (path == null) {
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('funread-reader-')))!;
    addTearDown(() => folder.delete(recursive: true));
    path = folder.path;
  }
  final root = path;
  final db = (await tester.runAsync(() => Library.open(root, 'zh_CN')))!;
  addTearDown(db.close);
  return db;
}

Future<void> _waitForProgress(WidgetTester tester, Library db, String url, (int, int) expected) async {
  (int, int)? actual;
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    final book = (await tester.runAsync(() => db.book(url)))!;
    actual = (book['durChapterIndex'] as int, book['durChapterPos'] as int);
    if (actual == expected) break;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
  expect(actual, expected);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled reader tables cover contextual characters and exclusions via FFI', () async {
    final traditional = await ReadingText.create('干部 干杯 发型 发现 㓆', {'converter': 2});
    expect(traditional.text, '幹部 乾杯 髮型 發現 𠗣');
    final simplified = await ReadingText.create('書 機車 槃 𠗣', {'converter': 1});
    expect(simplified.text, '书 機車 槃 㓆');
  });

  test('网页空格实体按连续段合并，保留单个带引号的示例和其他字面 HTML', () {
    for (final token in ['&nbsp;', '&amp;nbsp;', '&amp;amp;nbsp;', '&AMP;amp;#x0a0;', '&#160;', '&#xA0;', '&#xa0;', '\u00a0']) {
      expect(normalizeOnlineSpaces('甲${token * 8}乙'), '甲 乙');
      expect(normalizeOnlineSpaces('甲$token乙'), '甲 乙');
      expect(chapterParagraphs(normalizeOnlineSpaces('甲\n$token\n乙'), ''), '甲\n乙');
    }
    const examples = '“&nbsp;” 和 `&amp;nbsp;`、&#169;、&lt;img&gt;、甲&amp;乙、‘&amp;amp;nbsp;’、&amp;amp;lt;';
    expect(normalizeOnlineSpaces(examples), examples);
    final offsets = <List<int>>[];
    expect(normalizeOnlineSpaces('😀&nbsp;甲&#160;&#xa0;雪', offsets: offsets), '😀 甲 雪');
    expect(offsets, [[8, 3], [21, 5]]);
  });

  test('已缓存在线章节离线去空格实体和空段，插图、书签、搜索保留坐标，本地和手改原样显示', () async {
    final root = await Directory.systemTemp.createTemp('fr-cached-spaces-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const origin = 'https://cached.test';
    const url = 'cached-book';
    const style = {'converter': 2, 'indent': 2};
    db.preferences({'readingStyle': style});
    await db.importSources(false, false, [{'bookSourceUrl': origin, 'bookSourceName': '旧书源'}]);
    final source = await db.source(false, origin);
    await db.onlineBook({
      'origin': origin, 'bookUrl': url, 'tocUrl': 'toc', 'name': '旧书', 'author': '甲',
    }, [
      {'title': '第一章', 'url': 'c', 'volume': false, 'vip': false, 'pay': false},
    ], source['lastUpdateTime']);
    final book = (await db.book(url))!;
    final chapters = await db.readingDirectory(book);
    final row = chapters.single;
    final raw = '第一章\n${'&nbsp;' * 8}㓆😀甲&nbsp;乙\n\n&nbsp;\n&amp;nbsp;&amp;amp;nbsp;&#xA0;&#160;雪';
    final mark = raw.indexOf('雪');
    await db.cacheText(source, row, ChapterContent(raw, ['$origin/figure'], [mark]));
    final page = await chapterSource(db, book, null, chapters, 0);
    expect(page.text, raw);
    expect(page.anchors, [mark]);
    final filtered = await db.filteredChapter(book, row, page.text, anchors: page.anchors);
    final shown = await ReadingText.fromChapter(filtered, style);
    expect(shown.text, '　　𠗣😀甲 乙\n　　雪');
    expect(shown.original(shown.text.indexOf('雪')), mark);
    expect(shown.rendered(mark), shown.text.indexOf('雪'));
    final image = shown.withImages(filtered.anchors);
    expect(image.text, '　　𠗣😀甲 乙\n　　\ufffc雪');
    expect(image.original(image.text.indexOf('雪')), mark);
    final hits = searchChapterMatches(row: row, title: row['title'], body: shown, query: '雪');
    expect(hits[0].position, mark);
    await db.bookmark(row, hits[0].position, '雪', '旧缓存');
    expect((await db.marks(book)).single['chapterPos'], mark);
    final web = LibraryWeb(db, root);
    final fields = {'url': [url], 'index': ['0']};
    expect(await web.handle('/getBookContent', fields, '', null, () => true), shown.text);
    expect(await db.cachedText(row), raw);
    final txt = await exportBook(db, book, chapters, false);
    expect(await txt.readAsString(), endsWith('第一章\n　　㓆😀甲 乙\n　　雪'));
    final epub = await exportBook(db, book, chapters, true);
    final otherRoot = await root.createTemp('cached-epub-');
    final other = await Library.open(otherRoot.path, 'zh_CN');
    addTearDown(other.close);
    final exportedUrl = await importPrivateBook(other, otherRoot, epub.name, epub.saveTo);
    final exported = await other.localChapter((await other.directory(exportedUrl)).last);
    expect(exported, contains('㓆😀甲 乙'));
    expect(exported, isNot(contains('&nbsp;')));
    expect(await db.cachedText(row), raw);
    const literal = '&nbsp;&nbsp;甲&amp;nbsp;乙';
    await db.editChapter(row, null, row['title'], literal);
    expect(await web.handle('/getBookContent', fields, '', null, () => true), '　　$literal');
    expect(await db.chapterEdit(row), literal);
    expect(await (await exportBook(db, book, chapters, false)).readAsString(), endsWith('　　$literal'));
    final path = await importPrivateBook(db, root, '本地.txt', (path) async {
      await File(path).writeAsString('第一章\n$literal');
    });
    fields['url'] = [path];
    expect(await web.handle('/getBookContent', fields, '', null, () => true), '　　$literal');
    final local = (await db.book(path))!;
    final localText = await exportBook(db, local, await db.directory(path), false);
    expect(await localText.readAsString(), endsWith('　　$literal'));
  });

  test('Web 刷新 TXT 复用原版规则，保留 BOM、空白起始和已编辑的标题', () async {
    final root = await Directory.systemTemp.createTemp('fr-web-local-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    await db.seedToc();
    final web = LibraryWeb(db, root);
    for (final (name, prefix, title) in [('utf8', '\ufeff', '前言'), ('prefixed', '\n', '第一章 开篇')]) {
      final text = '$prefix第一章 开篇\r\n起点😀\r\n第二章 雪\r\n终点';
      final path = await importPrivateBook(db, root, '$name.txt', (path) async {
        await File(path).writeAsString(text);
      });
      Future<List> request(String route) async => await web.handle(route, {
        'url': [path],
      }, '', null, () => true) as List;
      final rows = await request('/getChapterList');
      expect(rows.map((r) => r['title']), [title, '第二章 雪']);
      expect(await request('/refreshToc'), rows);
      await db.editChapter(rows.last, null, '手改雪景', null);
      await expectLater(request('/refreshToc'), throwsFormatException);
      expect((await request('/getChapterList')).last['title'], '手改雪景');
      expect(await File(path).readAsBytes(), utf8.encode(text));
    }
  });

  test('文件变更后打开本地书自动按章名恢复进度与书签，已有手动编辑时保留原目录', () async {
    final root = await Directory.systemTemp.createTemp('fr-replaced-local-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const text = '第一章 开篇\n山中有雪😀\n第二章 落日\n夕阳西下';
    final path = await importPrivateBook(db, root, '山川.txt', (path) async {
      await File(path).writeAsString(text);
    });
    final file = File(path), book = (await db.book(path))!, chapters = await db.directory(path);
    await db.progress(book, chapters.last, 4, DateTime.now().millisecondsSinceEpoch);
    await db.bookmark(chapters.first, 2, '开篇', '手记');
    final changed = DateTime.now().add(const Duration(minutes: 1));
    await file.writeAsString('序章\n序言\n$text');
    await file.setLastModified(changed);
    final state = await openReader(db, 'text', path);
    expect(state['book']['latestChapterTime'], greaterThanOrEqualTo((await file.lastModified()).millisecondsSinceEpoch));
    expect(state['index'], 2);
    expect(state['position'], 4);
    expect(state['chapter']['url'], chapters.last['url']);
    expect((await db.marks(book)).single['chapterIndex'], 1);
    await db.editChapter(state['chapter'], null, '手改章名', '手写正文');
    await file.setLastModified(changed.add(const Duration(minutes: 1)));
    final edited = await openReader(db, 'text', path);
    expect(edited['chapter']['title'], '手改章名');
    expect(await db.localChapter(edited['chapter']), '手写正文');
  });

  test('Web 重读受管 EPUB 和 Markdown，保留逆序、书签、正文和已编辑的章名', () async {
    final root = await Directory.systemTemp.createTemp('fr-refresh-local-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final md = await importPrivateBook(db, root, '山川.md', (path) async {
      await File(path).writeAsString('第一章 开篇\n山中有雪😀\n第二章 落日\n夕阳西下');
    });
    final source = (await db.book(md))!;
    final epub = await exportBook(db, source, await db.directory(md), true);
    final otherRoot = await root.createTemp('other-');
    final other = await Library.open(otherRoot.path, 'zh_CN');
    addTearDown(other.close);
    final exported = await importPrivateBook(other, otherRoot, epub.name, epub.saveTo);
    for (final (library, directory, path) in [(db, root, md), (other, otherRoot, exported)]) {
      final web = LibraryWeb(library, directory);
      Future<List> request(String route) async => await web.handle(route, {
        'url': [path],
      }, '', null, () => true) as List;
      final book = (await library.book(path))!;
      final original = await library.directory(path);
      await library.reverseToc(book, 0, original.first['url'], true);
      final rows = await request('/getChapterList');
      expect(rows.first['title'], original.last['title']);
      final body = await library.localChapter(rows.first);
      await library.bookmark(rows.first, 2, '夕阳', '手记');
      expect(await request('/refreshToc'), rows);
      expect(await library.localChapter(rows.first), body);
      final mark = (await library.marks(book)).single;
      expect(mark['chapterIndex'], 0);
      expect(mark['chapterPos'], 2);
      await library.editChapter(rows.first, null, '手改落日', '手写正文');
      await expectLater(request('/refreshToc'), throwsFormatException);
      expect((await request('/getChapterList')).first['title'], '手改落日');
      expect(await library.localChapter(rows.first), '手写正文');
    }
  });

  test('删除书源后 Web 保留本地目录、已缓存及手改正文，刷新和读取缺失章节明确失败', () async {
    final root = await Directory.systemTemp.createTemp('fr-deleted-source-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const origin = 'https://removed.test', url = 'cached-book';
    await db.importSources(false, false, [{'bookSourceUrl': origin, 'bookSourceName': '旧书源'}]);
    final source = await db.source(false, origin);
    await db.onlineBook({
      'origin': origin, 'bookUrl': url, 'tocUrl': 'toc', 'name': '旧书', 'author': '甲',
    }, [
      for (var i = 0; i < 3; i++) {'title': '章$i', 'url': 'c$i', 'volume': false, 'vip': false, 'pay': false},
    ], source['lastUpdateTime']);
    final rows = await db.directory(url);
    await db.cacheText(source, rows.first, const ChapterContent('章0\n&nbsp;&nbsp;雪'));
    await db.editChapter(rows[1], null, '章1', '&nbsp;甲');
    await db.removeSource(false, source);
    await expectLater(db.source(false, origin), throwsFormatException);
    final web = LibraryWeb(db, root);
    Future<dynamic> request(String endpoint, [int index = 0]) =>
        web.handle(endpoint, {'url': [url], 'index': ['$index']}, '', null, () => true);
    final catalog = await request('/getChapterList') as List;
    expect(catalog.map((row) => row['title']), ['章0', '章1', '章2']);
    expect(await request('/getBookContent'), '　　雪');
    expect(await request('/getBookContent', 1), '　　&nbsp;甲');
    await expectLater(request('/getBookContent', 2), throwsFormatException);
    await expectLater(request('/refreshToc'), throwsFormatException);
    expect(await db.cachedText(rows.first), '章0\n&nbsp;&nbsp;雪');
  });

  test('Web 正文和换源字数按原版去空行、缩进各段，不删除不间断空格', () {
    const raw = '\n　甲😀　\r\n\t\n  乙\t\n　\n\u00a0丙\u00a0\n';
    expect(chapterParagraphs(raw, '　　'), '　　甲😀\n　　乙\n　　\u00a0丙\u00a0');
    expect(chapterParagraphs(raw, ''), '甲😀\n乙\n\u00a0丙\u00a0');
    expect(chapterParagraphs('  \n　\t', '　'), isEmpty);
  });

  test('阅读和搜索去空段后，简繁、书签和插图仍回到同一 UTF16 位置', () async {
    const raw = '题\n　 㓆😀  \n\n　\t\n　 雪乙  \n';
    const converted = '题\n　 𠗣😀  \n\n　\t\n　 雪乙  \n';
    final mark = raw.indexOf('雪');
    final shown = await ReadingText.fromChapter((
      text: converted, titleOffset: 2, prefix: 2, onlineSpaces: false, effective: <int>[], anchors: [mark], conversion: [[3, 4]],
    ), {'converter': 2, 'indent': 2});
    expect(shown.text, '　　𠗣😀\n　　雪乙');
    expect(shown.original(shown.text.indexOf('雪')), mark);
    expect(shown.original(shown.text.length), raw.length);
    expect(shown.rendered(raw.length), shown.text.length);
    expect(shown.rendered(mark), shown.text.indexOf('雪'));
    final image = shown.withImages([mark]);
    expect(image.text, '　　𠗣😀\n　　\ufffc雪乙');
    expect(image.original(image.text.indexOf('雪')), mark);
    expect(image.rendered(mark), image.text.indexOf('雪'));
    final hits = searchChapterMatches(row: const {'index': 1, 'url': 'c'}, title: '题', body: shown, query: '雪');
    expect(hits[0].position, mark);
  });

  test('标题和正文先简繁后净化，插图、搜索、书签共用原始偏移，导出只转换标题', () async {
    final root = await Directory.systemTemp.createTemp('fr-convert-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const style = {'converter': 2, 'indent': 2};
    const title = '第一章 书㓆';
    const body = '广告㓆书😀雪';
    const raw = '$title\n$body';
    final path = await importPrivateBook(db, root, '山海.txt', (path) async {
      await File(path).writeAsString(raw);
    });
    final book = (await db.book(path))!;
    await db.importRules('replaceRule', [
      {'name': '去广告', 'pattern': '廣告', 'replacement': '', 'scopeContent': true,
        'scopeTitle': false, 'isEnabled': true, 'isRegex': false},
      {'name': '保留替换后的简体', 'pattern': '書', 'replacement': '书页', 'scopeContent': true,
        'scopeTitle': true, 'isEnabled': true, 'isRegex': false},
    ]);
    db.preferences({'readingStyle': style});
    final chapter = (await db.readingDirectory(book)).single;
    expect(chapter['title'], '第一章 书页𠗣');
    expect(chapter['convertedTitle'], '第一章 書𠗣');
    expect(chapter['rawTitle'], title);
    await db.displayTitles(book, [chapter], converter: 0);
    expect(chapter['title'], title);
    expect(chapter.containsKey('convertedTitle'), isFalse);
    await db.displayTitles(book, [chapter]);
    expect(chapter['title'], '第一章 书页𠗣');
    expect(chapter['rawTitle'], title);
    final start = title.length + 1;
    final filtered = await db.filteredChapter(book, chapter, raw, anchors: [start + 3, raw.length]);
    expect(filtered.effective, hasLength(2));
    expect(filtered.titleOffset, start);
    expect(filtered.anchors, [start + 1, start + '㓆书页😀雪'.length]);
    final displayed = await ReadingText.fromChapter(filtered, style);
    expect(displayed.text, '　　𠗣书页😀雪');
    expect(displayed.withImages(filtered.anchors).text, '　　𠗣\ufffc书页😀雪\ufffc');
    final hits = searchChapterMatches(row: chapter, title: chapter['title'], body: displayed, query: '雪');
    final mark = hits[0].position;
    expect(mark, start + '㓆书页😀'.length);
    expect(displayed.rendered(mark), displayed.text.indexOf('雪'));
    await db.bookmark(chapter, mark, '雪', '简繁与净化');
    expect((await db.marks(book)).single['chapterPos'], mark);
    final unfiltered = await db.filteredChapter(book, chapter, raw, useReplace: false);
    expect((await ReadingText.fromChapter(unfiltered, style)).text, '　　廣告𠗣書😀雪');
    final full = await ReadingText.fromChapter(filtered, style, reveal: true);
    expect(full.text, '　　第一章 書𠗣\n　　𠗣书页😀雪');
    expect(full.original(full.text.indexOf('雪')), mark);
    final web = LibraryWeb(db, root);
    final fields = {'url': [path], 'index': ['0']};
    final rows = await web.handle('/getChapterList', fields, '', null, () => true) as List;
    expect(rows.single['title'], title);
    expect(rows.single.keys, isNot(contains('variable')));
    expect(rows.single.keys, isNot(contains('rawTitle')));
    expect(rows.single.keys, isNot(contains('convertedTitle')));
    expect(await web.handle('/getBookContent', fields, '', null, () => true), '　　𠗣书页😀雪');
    final txt = await exportBook(db, book, [chapter], false);
    expect(await txt.readAsString(), endsWith('第一章 书页𠗣\n　　$body'));
    final epub = await exportBook(db, book, [chapter], true);
    final otherRoot = await root.createTemp('epub-');
    final other = await Library.open(otherRoot.path, 'zh_CN');
    addTearDown(other.close);
    final url = await importPrivateBook(other, otherRoot, epub.name, epub.saveTo);
    final exported = (await other.directory(url)).last;
    expect(exported['title'], '第一章 书页𠗣');
    expect(await other.localChapter(exported), contains(body));
    expect(await db.localChapter(chapter), raw);
  });

  test('全文搜索保留简繁扩展字前后的 UTF16 位置，重排后按本章命中序号定位', () async {
    const row = {'index': 3, 'url': 'chapter'};
    const style = {'converter': 2, 'indent': 2};
    final body = await ReadingText.create('标题\n😀㓆雪😀㓆', style, hidden: 3);
    final hits = searchChapterMatches(row: row, title: '标题', body: body, query: '𠗣');
    expect([for (var i = 0; i < hits.length; i++) hits[i].position], [5, 9]);
    final matches = BookMatches('𠗣', hits, 1, false);
    expect(matches.locate(body), const TextRange(start: 9, end: 10));
    final edited = await ReadingText.create('标题\n😀㓆😀㓆', style, hidden: 3);
    expect(matches.locate(edited), const TextRange(start: 8, end: 9));
    expect(matches.locate(await ReadingText.create('雪', style)), isNull);
  });

  test('密集搜索按章节保存位置，稀疏摘录避免切断表情，过滤不可见章时保留结果指向', () {
    const first = {'index': 0, 'url': 'a'}, second = {'index': 1, 'url': 'b'};
    final hits = searchChapterMatches(row: first, title: '雪', body: ReadingText('雪😀' * 20000, [], []), query: '雪');
    final rare = searchChapterMatches(row: second, title: '山',
        body: ReadingText('${'林' * 256}😀${'林' * 19}雪${'林' * 19}😀', [], []), query: '雪');
    hits.addAll(rare);
    expect(hits.length, 20002);
    expect(hits[0].heading, isTrue);
    expect(hits[1].position, 0);
    expect(hits[20000].position, 19999 * 3);
    expect(hits[20000].ordinal, 19999);
    final matches = BookMatches('雪', hits, 20001, false);
    expect(matches.current.before, startsWith('😀'));
    expect(matches.current.after, endsWith('😀'));
    expect(matches.visibleIn([first]), isNull);
    final selected = matches.visibleIn([second])!;
    expect(selected.selected, 0);
    expect(selected.current, matches.current);
    expect(selected.hits.length, 1);
    expect(matches.visibleIn([first, {...second, 'url': 'changed'}]), isNull);
  });

  testWidgets('a search offset survives reflow and reopening the Rust library with conversion disabled', (
    tester,
  ) async {
    final db = await _library(tester);
    final folder = Directory(db.directoryPath);
    final body = '第二章\n${List.filled(36, '㓆😀山\n').join()}雪';
    final url = (await tester.runAsync(
      () => importPrivateBook(db, folder, '《山海》作者：甲.txt', (path) async {
        await File(path).writeAsString('第一章\n风\n$body');
      }),
    ))!;
    final pages = find.byType(ReadingPages);
    Future<void> show(Library library, Map style) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LibraryReader(
            library: library,
            url: url,
            recordTime: false,
            fontSize: 20,
            style: style,
            dark: false,
            onFontSize: (_) {},
            onStyle: (_) {},
          ),
        ),
      );
      await _waitFor(tester, pages);
      await tester.pumpAndSettle();
    }

    await show(db, {'converter': 2, 'indent': 2});
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索正文与离线管理'));
    await _waitFor(tester, find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _waitFor(tester, find.text('找到 1 处'));
    await tester.tap(find.text('第二章'));
    await _waitFor(tester, find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    final displayed = tester.widget<ReadingPages>(pages);
    expect(displayed.page, greaterThan(0));
    expect(displayed.text, contains('𠗣😀山'));
    expect(displayed.highlight!.textInside(displayed.text), '雪');
    expect(displayed.highlight!.start, greaterThan(body.indexOf('雪')));

    await tester.pumpWidget(const SizedBox.shrink());
    final offset = body.indexOf('雪');
    await _waitForProgress(tester, db, url, (1, offset));
    await tester.runAsync(db.close);
    final reopened = await _library(tester, folder.path);
    final state = (await tester.runAsync(() => reopened.reader('text', url)))!;
    expect((state['index'], state['position']), (1, offset));
    await show(reopened, {});
    final restored = tester.widget<ReadingPages>(pages);
    expect(restored.text, body.substring('第二章\n'.length));
    expect(restored.page, restored.starts.lastIndexWhere((start) => start <= restored.text.indexOf('雪')));
    expect(restored.highlight, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('阅读界面切换简繁时按原位置重新加载正文和目录，净化结果不再二次转换', (tester) async {
    final db = await _library(tester);
    const title = '第一章 书㓆';
    final raw = '$title\n${'㓆😀山\n' * 36}雪书';
    final position = raw.indexOf('雪');
    final path = (await tester.runAsync(() async {
      await db.importRules('replaceRule', [
        {'name': '替换繁体书', 'pattern': '書', 'replacement': '书页', 'scopeContent': true,
          'scopeTitle': true, 'isEnabled': true, 'isRegex': false},
      ]);
      return importPrivateBook(db, Directory(db.directoryPath), '山海.txt', (path) async {
        await File(path).writeAsString(raw);
      });
    }))!;
    final changes = <int>[];
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: path, chapter: 0, position: position, recordTime: false, fontSize: 20,
      style: const {'indent': 2, 'tocUiUseReplace': true}, dark: false, onFontSize: (_) {},
      onStyle: (style) {
        db.preferences({'readingStyle': style});
        changes.add(style['converter'] ?? 0);
      },
    )));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    for (final enable in [true, false]) {
      await tap(pages);
      await tap(find.byTooltip('界面'));
      final convert = find.text('简/繁');
      await tester.ensureVisible(convert);
      await tester.pumpAndSettle();
      await tap(convert);
      await tap(find.text(enable ? '简体转繁体' : '关闭'));
      await tester.tapAt(const Offset(20, 12));
      final ending = enable ? '雪书页' : '雪书';
      await _waitFor(tester, find.byWidgetPredicate((w) => w is ReadingPages && w.text.endsWith(ending)));
      await tester.pumpAndSettle();
      final shown = tester.widget<ReadingPages>(pages);
      expect(shown.text, contains(enable ? '𠗣😀山' : '㓆😀山'));
      expect(shown.page, greaterThan(0));
      expect(shown.page, shown.starts.lastIndexWhere((at) => at <= shown.text.indexOf('雪')));
      await _waitForProgress(tester, db, path, (0, position));
      await tap(pages);
      await tap(find.byTooltip('目录'));
      await _waitFor(tester, find.text('$title(1/1)'));
      await tester.pumpAndSettle();
      expect(find.text(enable ? '第一章 书页𠗣' : title), findsOneWidget);
      await tap(find.byType(BackButton));
      if (find.byTooltip('目录').evaluate().isNotEmpty) await tap(pages);
    }
    expect(changes, [2, 0]);
    expect(await tester.runAsync(() async => db.localChapter((await db.directory(path)).single)), raw);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('阅读菜单编辑书源改地址后保留当前章节和原缓存，撤下旧书源入口', (tester) async {
    final db = await _library(tester);
    const origin = 'https://old.invalid', moved = 'https://new.invalid', url = 'read-on-edit';
    final row = (await tester.runAsync(() async {
      await db.importSources(false, false, [{'bookSourceUrl': origin, 'bookSourceName': '原书源'}]);
      final source = await db.source(false, origin);
      await db.onlineBook({
        'origin': origin, 'bookUrl': url, 'tocUrl': 'toc', 'name': '缓存书', 'author': '甲',
      }, [
        {'title': '第一章', 'url': 'c', 'volume': false, 'vip': false, 'pay': false},
      ], source['lastUpdateTime']);
      final row = (await db.directory(url)).single;
      await db.cacheText(source, row, const ChapterContent('离线正文'));
      return row;
    }))!;
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: url, recordTime: false, fontSize: 20, style: const {'preDownloadNum': 0},
      dark: false, onFontSize: (_) {}, onStyle: (_) {},
    )));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.text('原书源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑书源'));
    final address = find.byKey(const ValueKey((0, 'bookSourceUrl')));
    await _waitFor(tester, address);
    await tester.pumpAndSettle();
    await tester.enterText(address, moved);
    await tester.tap(find.byTooltip('保存'));
    await _waitFor(tester, find.byTooltip('章节操作'));
    await tester.pumpAndSettle();
    await _waitFor(tester, find.descendant(of: find.byType(AppBar), matching: find.text('书源')));
    await tester.pumpAndSettle();
    expect(find.text('原书源'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.widget<ReadingPages>(pages).text, contains('离线正文'));
    expect(await tester.runAsync(() => db.cachedText(row)), '离线正文');
    expect((await tester.runAsync(() => db.book(url)))!['origin'], origin);
    expect(await tester.runAsync(() => db.findSource(false, origin)), isNull);
    expect((await tester.runAsync(() => db.source(false, moved)))!['bookSourceName'], '原书源');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('旧缓存阅读和编辑器隐藏空格实体，跨页搜索和原有书签跳转仍使用旧位置', (tester) async {
    final db = await _library(tester);
    const url = 'cached-reader';
    const origin = 'https://cached.test';
    const style = {'converter': 2, 'indent': 2, 'preDownloadNum': 0};
    db.preferences({'readingStyle': style});
    final line = "${'&nbsp;' * 8}㓆😀山\n\n&nbsp;\n";
    final raw = '第一章 书\n${line * 36}&#160;雪😀\n\n&nbsp;\n&amp;nbsp;&amp;nbsp;书';
    final mark = raw.indexOf('㓆');
    final row = (await tester.runAsync(() async {
      await db.importSources(false, false, [{'bookSourceUrl': origin, 'bookSourceName': '旧书源'}]);
      final source = await db.source(false, origin);
      await db.onlineBook({
        'origin': origin, 'bookUrl': url, 'tocUrl': 'toc', 'name': '旧书', 'author': '甲',
      }, [
        {'title': '第一章 书', 'url': 'c', 'volume': false, 'vip': false, 'pay': false},
      ], source['lastUpdateTime']);
      final row = (await db.directory(url)).single;
      await db.cacheText(source, row, ChapterContent(raw));
      await db.bookmark(row, mark, '㓆😀山', '历史书签');
      return row;
    }))!;
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: url, recordTime: false, fontSize: 20, style: style,
      dark: false, onFontSize: (_) {}, onStyle: (_) {},
    )));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    final display = '${'　　𠗣😀山\n' * 36}　　雪😀\n　　書';
    expect(tester.widget<ReadingPages>(pages).text, display);
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('章节操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑内容'));
    await _waitFor(tester, find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, display);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => db.chapterEdit(row)), isNull);
    expect(await tester.runAsync(() => db.cachedText(row)), raw);
    await tester.tap(find.byTooltip('搜索正文与离线管理'));
    await _waitFor(tester, find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _waitFor(tester, find.text('找到 1 处'));
    final match = find.byWidgetPredicate((w) => w is ListTile && w.onTap != null && w.subtitle != null);
    await _waitFor(tester, match);
    await tester.tap(match.first);
    await _waitFor(tester, find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    final hit = tester.widget<ReadingPages>(pages);
    expect(hit.highlight!.textInside(hit.text), '雪');
    expect(hit.page, greaterThan(0));
    expect(hit.highlight!.start, display.indexOf('雪'));
    await _waitForProgress(tester, db, url, (0, raw.indexOf('雪')));
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('目录'));
    await _waitFor(tester, find.text('书签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签'));
    await _waitFor(tester, find.text('历史书签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('历史书签'));
    await _waitForProgress(tester, db, url, (0, mark));
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    final restored = tester.widget<ReadingPages>(pages);
    expect(restored.page, 0);
    expect(restored.text, display);
    expect(await tester.runAsync(() => db.cachedText(row)), raw);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('移除重复标题只影响显示，保留按章生效，命中标题仍有高亮', (tester) async {
    final db = await _library(tester);
    final folder = Directory(db.directoryPath);
    const body = '第一章\n㓆😀风雪';
    final url = (await tester.runAsync(() => importPrivateBook(db, folder,
        '《山海》作者：甲.txt', (path) async {
          await File(path).writeAsString('$body\n第二章\n重逢');
        })))!;
    final pages = find.byType(ReadingPages);
    Future<void> show(Library library) async {
      await tester.pumpWidget(MaterialApp(home: LibraryReader(
        library: library, url: url, recordTime: false, fontSize: 20, style: const {},
        dark: false, onFontSize: (_) {}, onStyle: (_) {},
      )));
      await _waitFor(tester, pages);
      await tester.pumpAndSettle();
    }
    await show(db);
    expect(tester.widget<ReadingPages>(pages).text.trim(), '㓆😀风雪');
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索正文与离线管理'));
    await _waitFor(tester, find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第一章');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _waitFor(tester, find.text('找到 1 处'));
    final result = find.widgetWithText(ListTile, '第一章');
    await _waitFor(tester, find.byWidgetPredicate((w) => w is ListTile && w.onTap != null && w.subtitle != null));
    await tester.tap(result);
    await _waitFor(tester, find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    final hit = tester.widget<ReadingPages>(pages);
    expect(hit.highlight!.textInside(hit.text), '第一章');
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pump();
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    expect(tester.widget<ReadingPages>(pages).text.trim(), '㓆😀风雪');
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('章节操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除重复标题'));
    await tester.pumpAndSettle();
    await _waitFor(tester, find.byWidgetPredicate((w) => w is ReadingPages && w.text.startsWith(body)));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
    final reopened = await _library(tester, folder.path);
    await show(reopened);
    expect(tester.widget<ReadingPages>(pages).text.trim(), body);
    await tester.runAsync(() async {
      final book = (await reopened.book(url))!;
      final chapters = await reopened.readingDirectory(book);
      final second = await reopened.filteredChapter(book, chapters.last, '《山海》：第二章\n重逢');
      expect(second.titleOffset, '《山海》：第二章\n'.length);
      await reopened.keepTitle(chapters.first, false);
      final first = await reopened.filteredChapter(book, chapters.first, body);
      final shown = await ReadingText.create(first.text, {'converter': 2, 'indent': 2}, hidden: first.titleOffset!);
      final mark = shown.original(shown.text.indexOf('雪'));
      expect(mark, body.indexOf('雪'));
      expect(shown.rendered(mark), shown.text.indexOf('雪'));
      await reopened.bookmark(chapters.first, mark, '雪', '书签');
      expect((await reopened.marks(book)).single['chapterPos'], mark);
      expect(await reopened.localChapter(chapters.first), startsWith(body));
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('模拟追读按天解锁，未解锁任何章节时仍能关闭并恢复进度', (tester) async {
    final db = await _library(tester);
    final url = (await tester.runAsync(() => importPrivateBook(db, Directory(db.directoryPath),
        '《山海》作者：甲.txt', (path) async {
          await File(path).writeAsString('第一章\n春风\n第二章\n冬雪\n第三章\n重逢');
        })))!;
    final now = DateTime.now();
    await tester.runAsync(() async {
      final chapters = await db.directory(url);
      expect(chapters, hasLength(3));
      final book = (await db.book(url))!;
      await db.progress(book, chapters.last, 4, now.millisecondsSinceEpoch);
      await db.bookSimulation(book, 0, 1, true, now);
      final today = await db.reader('text', url);
      expect((today['visible'], today['index']), (1, 0));
      await db.bookSimulation(today['book'], 0, 1, true, now.add(const Duration(days: 4)));
      expect((await db.reader('text', url))['visible'], 0);
    });
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: url, recordTime: false, fontSize: 20, style: const {},
      dark: false, onFontSize: (_) {}, onStyle: (_) {},
    )));
    await _waitFor(tester, find.text('模拟追读'));
    await tester.tap(find.text('模拟追读'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    expect(tester.widget<ReadingPages>(pages).text, contains('重逢'));
    await _waitForProgress(tester, db, url, (2, 4));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('反转目录后书签跳到同一段正文，重开书库仍保留顺序和位置', (tester) async {
    final db = await _library(tester);
    final folder = Directory(db.directoryPath);
    final url = (await tester.runAsync(() async {
      final path = await importPrivateBook(db, folder, '《山海》作者：甲.txt',
          (target) async { await File(target).writeAsString('第一章\n春风\n第二章\n冬雪'); });
      final chapters = await db.directory(path);
      expect(chapters, hasLength(2));
      await db.bookmark(chapters.last, 4, '冬雪', '雪落山中');
      return path;
    }))!;
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: url, recordTime: false, chapter: 0, position: 0, fontSize: 20,
      style: const {}, dark: false, onFontSize: (_) {}, onStyle: (_) {},
    )));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    await tester.pumpAndSettle();
    await tester.tap(pages);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('目录'));
    await _waitFor(tester, find.text('第二章'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('反转目录'));
    await _waitFor(tester, find.descendant(
      of: find.ancestor(of: find.text('第二章'), matching: find.byType(InkWell)),
      matching: find.byIcon(Icons.check),
    ));
    await tester.pumpAndSettle();
    await _waitForProgress(tester, db, url, (1, 0));
    expect(find.text('第一章(1/2)'), findsOneWidget);
    await tester.tap(find.text('书签'));
    await _waitFor(tester, find.text('雪落山中'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('雪落山中'));
    await _waitForProgress(tester, db, url, (0, 4));
    await _waitFor(tester, pages);
    expect(tester.widget<ReadingPages>(pages).text, contains('冬雪'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
    final reopened = await _library(tester, folder.path);
    final state = (await tester.runAsync(() => reopened.reader('text', url)))!;
    expect((state['index'], state['position'], state['chapter']['title']), (0, 4, '第二章'));
    expect(jsonDecode(state['book']['readConfig'])['reverseToc'], isTrue);
  });

  testWidgets('a cached manga restores its image, slider and page bookmarks after deleting the source', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final db = await _library(tester);
    const origin = 'https://example.org';
    const url = '$origin/book';
    await tester.runAsync(() async {
      await db.importSources(false, false, [
        {'bookSourceUrl': origin, 'bookSourceName': '漫画', 'bookSourceType': 2},
      ]);
      final source = await db.source(false, origin);
      await db.onlineBook(
        {'origin': origin, 'bookUrl': url, 'tocUrl': 'contents', 'name': '山海', 'author': '甲'},
        [
          {'title': '第一话', 'url': '$origin/1', 'volume': false, 'vip': false, 'pay': false},
        ],
        source['lastUpdateTime'],
      );
      final chapter = (await db.directory(url)).single;
      const id = '00000000-1111-2222-3333-444444444444';
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final directory = await Directory('${db.directoryPath}/media/$id').create(recursive: true);
      for (final page in [0, 1]) {
        await File('${directory.path}/$page').writeAsBytes(image);
      }
      await db.cacheMedia(source, chapter, jsonEncode([id, 2, false]));
      await db.progress((await db.book(url))!, chapter, 1, DateTime.now().millisecondsSinceEpoch);
      await db.removeSource(false, source);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryManga(
          library: db,
          url: url,
          flags: 16 | 128 | 512,
          settings: const {},
          save: (_, _) {},
          onFlags: (_) {},
        ),
      ),
    );
    final pages = find.byType(MangaPages);
    await _waitFor(tester, pages);
    final view = tester.widget<MangaPages>(pages);
    expect(view.rows.length, 2);
    expect(view.rows[view.rows.indexOf(view.state['current'])]['last'], isTrue);
    await _waitFor(tester, find.byWidgetPredicate((widget) => widget is RawImage && widget.image != null));
    await tester.longPressAt(const Offset(160, 120));
    await _waitFor(tester, find.text('2 / 2'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('上一张'));
    await tester.pump();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(pages);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    Future<void> openOptions() async {
      await tester.tap(find.byTooltip('更多选项'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    for (final size in [4, 2]) {
      await openOptions();
      final toggle = find.ancestor(
        of: find.text('隐藏漫画列表标题'), matching: find.byType(PopupMenuItem<int>),
      );
      await tester.ensureVisible(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final changed = tester.widget<MangaPages>(pages);
      expect(changed.rows.length, size);
      expect(changed.state['current'], view.state['current']);
      expect(changed.rows[changed.rows.indexOf(changed.state['current'])]['last'], isTrue);
    }
    await openOptions();
    expect(find.text('查看原图'), findsNothing);
    expect(find.text('添加书签'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('目录'));
    await _waitFor(tester, find.text('书签'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('书签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('添加书签'));
    await _waitFor(tester, find.text('第 2 页'));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.value, 1);
    slider.onChanged!(0);
    slider.onChangeEnd!(0);
    await tester.pump();
    final first = tester.widget<MangaPages>(pages);
    expect(first.rows[first.rows.indexOf(first.state['current'])]['last'], isFalse);
    await _waitForProgress(tester, db, url, (0, 0));
    await tester.tap(find.byTooltip('目录'));
    await _waitFor(tester, find.text('书签'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('书签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _waitFor(tester, find.text('第 2 页'));
    await tester.tap(find.text('第 2 页'));
    await _waitForProgress(tester, db, url, (0, 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('EPUB artwork leaves searchable UTF-16 offsets unchanged and reserves space', (tester) async {
    const text = '甲😀乙丙丁戊己庚辛壬癸';
    const size = Size(60, 60);
    const style = TextStyle(fontSize: 20, height: 1);
    final figures = <int, (int, double)>{};
    final starts = illustratedPages(text, size, style, TextScaler.noScaling, TextDirection.ltr, {
      3: [0, 1], text.length: [2],
    }, (_) => 35, figures: figures);
    expect(starts.take(3), [0, 3, 3]);
    expect(starts[3], lessThanOrEqualTo(6));
    expect(starts.last, text.length);
    expect(figures, {1: (0, 35.0), 2: (1, 35.0), starts.length - 1: (2, 35.0)});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReadingPages(
        text: text, starts: starts, page: 2, mode: 0, style: style, paper: Colors.white,
        illustration: (index) => figures.containsKey(index) ? const SizedBox(height: 35, child: Icon(Icons.image)) : null,
        onSelection: (_, _, _) {}, onPage: (_) {}, onTap: (_) {},
      )),
    ));
    expect(tester.getTopLeft(find.byType(SelectableText)).dy, 35);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).textSpan!.toPlainText(), text.substring(3, starts[3]));
    figures.clear();
    final single = illustratedPages('甲😀乙', size, style, TextScaler.noScaling, TextDirection.ltr, {
      0: [0], 3: [1, 2], 4: [3],
    }, (_) => 80, figures: figures, single: true, heading: 24);
    expect(single, [0, 0, 0, 3, 3, 3, 4]);
    expect(figures, {1: (0, 60.0), 3: (1, 60.0), 4: (2, 60.0), 6: (3, 60.0)});
  });

  testWidgets('跨页续行才分配字距，插图前的末行保持自然间距', (tester) async {
    for (final hasImage in [true, false]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReadingPages(
        text: '山路雪后', starts: const [0, 2], page: 0, mode: 0, style: const TextStyle(fontSize: 20),
        paper: Colors.white, align: TextAlign.justify, columnWidth: 100,
        illustration: (index) => hasImage && index == 1 ? const SizedBox.square(dimension: 40) : null,
        onSelection: (_, _, _) {}, onPage: (_) {}, onTap: (_) {},
      ))));
      final line = tester.widget<Text>(find.text('山路')).textSpan!;
      expect(line.style!.letterSpacing ?? 0, hasImage ? 0 : 60);
    }
  });

  testWidgets('行内图片占一个字，连续插图前后的搜索、书签位置保留原文 UTF-16 偏移', (tester) async {
    const raw = '甲😀乙';
    final rendered = (await ReadingText.create(raw, {})).withImages([3, 3, 4]);
    expect(rendered.text, '甲😀\ufffc\ufffc乙\ufffc');
    for (var i = 0; i <= raw.length; i++) {
      expect(rendered.original(rendered.rendered(i)), i);
    }
    expect(rendered.original(4), 3);
    expect(rendered.rendered(3), 5);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReadingPages(
      text: rendered.text, starts: const [0], page: 0, mode: 0, columnWidth: 600,
      highlight: const TextRange(start: 5, end: 6),
      style: const TextStyle(fontSize: 20), paper: Colors.white,
      inlineAt: (index) => Icon(Icons.image, key: ValueKey(index)),
      onSelection: (_, _, _) {}, onPage: (_) {}, onTap: (_) {},
    ))));
    for (final index in [3, 4, 6]) {
      expect(tester.getSize(find.byKey(ValueKey(index))), const Size.square(20));
    }
  });

  testWidgets('本书翻页动画与图片样式按原版联动，选单图时切换为覆盖', (tester) async {
    final db = await _library(tester);
    final url = (await tester.runAsync(() => importPrivateBook(db, Directory(db.directoryPath),
        '《山海》作者：甲.txt', (path) async {
          await File(path).writeAsString('第一章\n春风\n第二章\n冬雪');
        })))!;
    await tester.pumpWidget(MaterialApp(home: LibraryReader(
      library: db, url: url, recordTime: false, fontSize: 20, style: const {},
      dark: false, onFontSize: (_) {}, onStyle: (_) {},
    )));
    final pages = find.byType(ReadingPages);
    await _waitFor(tester, pages);
    Future<void> choose(String option, String value, int mode) async {
      await tester.pumpAndSettle();
      await tester.tap(pages);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('章节操作'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(option));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value));
      await _waitFor(tester, find.byWidgetPredicate((w) => w is ReadingPages && w.mode == mode));
    }
    await choose('翻页动画（本书）', '仿真', 3);
    await choose('图片样式', 'SINGLE', 5);
    final book = (await tester.runAsync(() => db.book(url)))!;
    expect(jsonDecode(book['readConfig'])['imageStyle'], 'SINGLE');
    expect(jsonDecode(book['readConfig'])['pageAnim'], 0);
    expect(tester.widget<ReadingPages>(pages).starts.take(2), [0, 0]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('two-column spreads retain UTF-16 offsets, odd final columns and original mode rules', (tester) async {
    final style = readingSettings({'doubleHorizontalPage': '2', 'padding': 12, 'underline': true, 'justify': false});
    expect(columnGap(style, const Size(700, 300), false), 24);
    expect(columnGap({...style, 'paddingRight': 5}, const Size(700, 300), false), 17);
    expect(readingSettings({'paddingTop': 200, 'paddingRight': 101, 'headerPaddingLeft': -1}), {'paddingTop': 200});
    expect(columnGap(style, const Size(300, 700), false), isNull);
    expect(columnGap({...style, 'animation': 4}, const Size(700, 300), false), isNull);
    expect(columnGap({...style, 'doubleHorizontalPage': '3'}, const Size(600, 900), true), 24);
    expect(columnGap({...style, 'doubleHorizontalPage': '1'}, const Size(300, 700), false), 24);
    final marks = <(int, String)>[];
    const columns = [0, 3, 4];
    final starts = spreadOffsets(columns, true);
    expect(starts, [0, 4]);
    Widget page(int index) => MaterialApp(
      home: Scaffold(
        body: ReadingPages(
          text: '甲😀乙丙', starts: starts, columns: columns, gap: 24, page: index,
          mode: 3, style: const TextStyle(fontSize: 20), paper: Colors.white,
          onSelection: (action, at, word) {
            expect(action, ReaderSelection.bookmark);
            marks.add((at, word));
          }, onPage: (_) {}, onTap: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(page(0));
    expect(tester.getTopLeft(find.text('乙')).dx, greaterThan(tester.getTopLeft(find.text('甲😀')).dx));
    await tester.longPressAt(tester.getTopLeft(find.text('甲😀')) + const Offset(6, 10));
    await tester.pumpAndSettle();
    final region = tester.state<SelectionAreaState>(find.byType(SelectionArea)).selectableRegion;
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    final range = tester.widget<SelectionListener>(find.byType(SelectionListener)).selectionNotifier.selection.range;
    expect((range?.startOffset, range?.endOffset), (0, 4));
    await tester.tap(find.text('书签'));
    await tester.pumpAndSettle();
    expect(marks, [(0, '甲😀乙')]);
    await tester.pumpWidget(page(1));
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text('丙'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
  });

  testWidgets('curl, vertical scrolling and a tap below the last line keep the page index', (tester) async {
    final pages = <int>[];
    final taps = <Offset>[];
    Widget show(int mode, int index) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          height: 360,
          child: ReadingPages(
            key: ValueKey(mode),
            text: '甲😀乙丙',
            starts: const [0, 3, 4],
            page: index,
            mode: mode,
            style: const TextStyle(fontSize: 20, color: Colors.black),
            paper: Colors.white,
            onSelection: (_, _, _) {},
            onTap: taps.add,
            onPage: pages.add,
          ),
        ),
      ),
    );
    await tester.pumpWidget(show(5, 0));
    for (final index in [1, 0]) {
      await tester.pumpWidget(show(5, index));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('甲😀'), findsOneWidget);
      expect(find.text('乙'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text(index == 0 ? '甲😀' : '乙'), findsOneWidget);
    }
    await tester.pumpWidget(show(3, 0));
    await tester.pumpWidget(show(3, 1));
    await tester.pump(const Duration(milliseconds: 175));
    await tester.pumpAndSettle();
    expect(find.text('乙'), findsOneWidget);
    await tester.tapAt(const Offset(160, 145));
    expect(taps.single, const Offset(160, 145));
    await tester.pumpWidget(show(4, 1));
    await tester.dragFrom(const Offset(160, 320), const Offset(0, -286));
    await tester.pumpAndSettle();
    expect(pages.last, 2);
    expect(find.text('丙'), findsOneWidget);
  });

  testWidgets('滚动点击按设置平滑滚动或直接跳转，中间页保留一行，末页可完整显示', (tester) async {
    Future<void> show(int page, {bool skip = false}) => tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SizedBox(width: 320, height: 360, child: ReadingPages(
        text: '甲乙丙', starts: const [0, 1, 2], page: page, mode: 4, noAnimScrollPage: skip, optimizeRender: true,
        style: const TextStyle(fontSize: 20, height: 1.5), paper: Colors.white,
        onTap: (_) {}, onPage: (_) {}, onSelection: (_, _, _) {},
      )),
    )));
    double pixels() => tester.widget<PageView>(find.byType(PageView)).controller!.offset;
    await show(0);
    await show(1);
    await tester.pump(const Duration(milliseconds: 90));
    expect(pixels(), inExclusiveRange(0, 330));
    await tester.pumpAndSettle();
    expect(pixels(), 330);
    await show(2, skip: true);
    expect(pixels(), 720);
    await show(1, skip: true);
    expect(pixels(), 390);
    await show(0, skip: true);
    expect(pixels(), 0);
  });

  testWidgets('底部对齐只补齐接近满页的行间距，分页与原文位置不变', (_) async {
    const style = TextStyle(fontSize: 20, height: 1);
    final leading = <int, double>{};
    final pages = pageOffsets('甲\n乙\n丙\n丁', const Size(200, 72), style, TextScaler.noScaling,
        TextDirection.ltr, leading: leading);
    expect(pages, [0, 6]);
    expect(leading.keys, [0]);
    expect(leading[0], closeTo(12 / 2 / 20, .001));
    final fractional = <int, double>{};
    expect(pageOffsets('甲\n乙\n丙\n丁', const Size(200, 73), style, TextScaler.noScaling,
        TextDirection.ltr, leading: fractional), pages);
    expect(fractional[0], closeTo(13 / 2 / 20, .001));
    expect(readingSettings({'bottomJustify': false})['bottomJustify'], isFalse);
  });

  testWidgets('标题参与余高分配，段距只占用段前位置，跨页行保留两端对齐', (_) async {
    const style = TextStyle(fontSize: 20, height: 1.2, letterSpacing: 0);
    final leading = <int, double>{};
    final pages = pageOffsets('甲\n乙\n丙\n丁', const Size(200, 114), style,
        TextScaler.noScaling, TextDirection.ltr, spacing: 5, header: 20, heading: true,
        glyphHeight: 20, leading: leading);
    expect(pages, [0, 6]);
    expect(leading[0], closeTo(2 / 20, .001));
    final rows = readingLines('甲\n乙\n丙', style, TextDirection.ltr, TextScaler.noScaling, 200,
        fontHeight: 1, spacing: 5, extra: leading[0]!, heading: true, justify: true, continues: false);
    expect(rows.map((line) => line.origin.dy), [2, 38, 74]);
    expect(rows.map((line) => line.span.toPlainText()).join(), '甲\n乙\n丙');
    final wrapped = readingLines('　　甲乙', style, TextDirection.ltr, TextScaler.noScaling, 90,
        fontHeight: 1, spacing: 5, extra: 0, heading: false, justify: true, continues: true);
    expect(wrapped.single.span.children!.first.style!.letterSpacing, 0);
    expect(wrapped.single.span.style!.letterSpacing, closeTo(10, .01));
    expect(wrapped.single.origin.dx, closeTo(-5, .01));
  });

  testWidgets('多行正文和页内空白均响应单击，滑动翻页不误触菜单', (tester) async {
    final taps = <Offset>[];
    final turns = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReadingPages(
      text: '甲乙\n丙丁\n下一页', starts: const [0, 6], page: 0, mode: 0, columnWidth: 800,
      style: const TextStyle(fontSize: 20, height: 1.2), paper: Colors.white,
      onSelection: (_, _, _) {}, onPage: turns.add, onTap: taps.add,
    ))));
    await tester.tapAt(const Offset(12, 10));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(650, 300), const Offset(-450, 0));
    await tester.pumpAndSettle();
    expect(taps, [const Offset(12, 10), const Offset(400, 300)]);
    expect(turns, [1]);
  });

  testWidgets('逐行排版可跨段选择，书签和复制仍引用含换行和表情的原文', (tester) async {
    const text = '甲😀\n　　乙';
    final marks = <(int, String)>[];
    String? copied;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReadingPages(
      text: text, starts: const [0], page: 0, mode: 0, columnWidth: 200,
      style: const TextStyle(fontSize: 20, height: 1.2), spacing: 5, paper: Colors.white,
      onSelection: (action, at, word) {
        if (action == ReaderSelection.copy) {
          copied = word;
        } else {
          expect(action, ReaderSelection.bookmark);
          marks.add((at, word));
        }
      }, onPage: (_) {}, onTap: (_) => fail('长按时触发了菜单'),
    ))));
    await tester.longPressAt(tester.getTopLeft(find.text('甲😀\n')) + const Offset(6, 10));
    await tester.pumpAndSettle();
    final region = tester.state<SelectionAreaState>(find.byType(SelectionArea)).selectableRegion;
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    final grips = find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is ReaderCursorPainter);
    expect(grips, findsNWidgets(2));
    expect(tester.getSize(grips.first), const Size.square(24));
    final selectedStyle = DefaultSelectionStyle.of(tester.element(find.text('甲😀\n')));
    expect(selectedStyle.selectionColor, const Color(0x63858585));
    for (final label in ['替换', '复制', '书签', '朗读', '字典']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('全文搜索'), findsNothing);
    await tester.tap(find.byTooltip('更多菜单'));
    await tester.pumpAndSettle();
    for (final label in ['全文搜索', '浏览器', '分享']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签'));
    await tester.pumpAndSettle();
    expect(marks, [(0, text)]);
    await tester.longPressAt(tester.getTopLeft(find.text('甲😀\n')) + const Offset(6, 10));
    await tester.pumpAndSettle();
    region.selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制'));
    await tester.pumpAndSettle();
    expect(copied, text);
  });

  test('段距保留实际字体高度的小数，缩进和选区仍使用原文位置', () {
    const body = '甲😀\n　　乙';
    const style = TextStyle(fontSize: 22, height: 1.5);
    final span = readingSpan(body, style, 8 * (26 / 22), hit: const TextRange(start: 1, end: 3));
    expect(span.toPlainText(), body);
    final indent = span.children!.singleWhere((part) => part.toPlainText() == '　　');
    expect((indent.style!.height! - style.height!) * style.fontSize!, closeTo(20.8, .001));
    final first = readingSpan('　　清晨，山里的邮差', style, 8);
    expect(first.children!.first.toPlainText(), '　　');
    expect(first.children!.first.style!.height, style.height);
    expect(first.toPlainText(), '　　清晨，山里的邮差');
  });

  testWidgets('自定义中文分行回避行首句号和行末书名号，压缩成对标点，连续标点回溯', (_) async {
    const style = TextStyle(fontSize: 10, height: 1);
    List<PositionedLine> lines(String text, double width) => readingLines(
      text, style, TextDirection.ltr, TextScaler.noScaling, width, fontHeight: 1,
      spacing: 0, extra: 0, heading: false, justify: true, continues: false, useZhLayout: true,
    );
    List<String> rows(String text, int columns) =>
        lines(text, columns * 10.0).map((line) => line.span.toPlainText()).toList();
    expect(rows('甲乙。', 2), ['甲', '乙。']);
    expect(rows('甲《乙', 2), ['甲', '《乙']);
    expect(rows('《乙》', 2), ['《乙》']);
    expect(rows('甲！》', 2), ['甲！》']);
    expect(lines('甲！》', 20).single.span.style!.letterSpacing, lessThan(0));
    expect(rows('甲乙丙！！》', 4), ['甲乙', '丙！！》']);
    expect(rows('　　清晨，渡口', 4), ['　　清', '晨，渡口']);
    expect(rows('甲乙。😀', 2), ['甲', '乙。', '😀']);
  });

  testWidgets('自定义分行共用绘制、分页和插图断点，换行、空段、组合字与表情保留原文位置', (_) async {
    const text = '甲乙。😀\r\n\n　　清晨，渡口\r乙e\u0301👨‍👩‍👧‍👦《春》';
    const style = TextStyle(fontSize: 10, height: 1);
    const scale = TextScaler.noScaling;
    const direction = TextDirection.ltr;
    const size = Size(20, 10);
    final offsets = pageOffsets(text, size, style, scale, direction, useZhLayout: true);
    final rows = readingLines(text, style, direction, scale, size.width, fontHeight: 1, spacing: 0,
        extra: 0, heading: false, justify: true, continues: false, useZhLayout: true);
    final pieces = rows.map((line) => line.span.toPlainText()).toList();
    expect(pieces.join(), text);
    expect(pieces.length, offsets.length);
    final boundaries = {0};
    var length = 0;
    for (final cluster in text.characters) {
      length += cluster.length;
      boundaries.add(length);
    }
    for (final (i, offset) in offsets.indexed) {
      expect(boundaries, contains(offset));
      expect(text.substring(offset, i + 1 < offsets.length ? offsets[i + 1] : text.length), pieces[i]);
    }
    final figures = <int, (int, double)>{};
    expect(illustratedPages('甲乙。😀', size, style, scale, direction, {3: [0]}, (_) => 10,
        figures: figures, single: true, useZhLayout: true), [0, 1, 3, 3]);
    expect(figures, {2: (0, 10.0)});
  });

  testWidgets('paragraph spacing increases page count without changing highlight offsets', (_) async {
    const text = '甲😀\r\n乙\n丙\n丁';
    const style = TextStyle(fontSize: 16, height: 1.25);
    final span = readingSpan(text, style, 15, hit: const TextRange(start: 1, end: 6));
    expect(span.toPlainText(), text);
    final paragraphs = readingSpan('甲\n　　乙\n\n😀丙', style, 15);
    expect(paragraphs.children!.first.toPlainText(), '甲\n');
    expect(paragraphs.children![1].toPlainText(), '　　');
    expect(readingSpan('甲\n　　乙', style, 0).toPlainText(), '甲\n　　乙');
    expect(paragraphs.children!.last.toPlainText(), '丙');
    expect(paragraphs.toPlainText(), '甲\n　　乙\n\n😀丙');
    List<int> pages(double spacing) => pageOffsets(text, const Size(200, 90), style,
        TextScaler.noScaling, TextDirection.ltr, spacing: spacing);
    expect(pages(0), [0]);
    expect(pages(15).length, greaterThan(1));
    expect(readingSettings({'paragraphSpacing': 21}), isNot(contains('paragraphSpacing')));
  });

  testWidgets('长 UMD 分页保留每个短段落、空行与跨页 UTF-16 位置', (_) async {
    const style = TextStyle(fontSize: 22, height: 1.4);
    final text = '${'　　行\n' * 8191}　　甲😀乙';
    final lines = measureReadingLines(text, style, TextDirection.ltr, TextScaler.noScaling, 285);
    expect(lines.map((line) => line.start), List.generate(8192, (i) => 4 * i));
    final pages = pageOffsets(text, const Size(285, 540), style, TextScaler.noScaling, TextDirection.ltr, spacing: 8);
    expect(pages, List.generate(745, (i) => i * 44));
    expect(text.substring(pages.last), endsWith('　　甲😀乙'));
    for (final direction in TextDirection.values) {
      final rows = measureReadingLines('甲😀\r\n\n乙\u2029　 \n丙', style, direction, TextScaler.noScaling, 285);
      expect(rows.map((line) => line.start), [0, 5, 6, 8, 11]);
    }
  });

  testWidgets('reflow preserves full text and surrogate pairs', (_) async {
    final text = List.filled(10, '甲😀乙\r\n第二行\n').join();
    for (final width in [110.0, 200.0]) {
      final offsets = pageOffsets(
        text,
        Size(width, 64),
        const TextStyle(fontSize: 16, height: 1.5),
        TextScaler.noScaling,
        TextDirection.ltr,
      );
      expect(offsets.length, greaterThan(1));
      expect(offsets.first, 0);
      for (final start in offsets) {
        expect(text.codeUnitAt(start) & 0xfc00, isNot(0xdc00));
      }
    }
  });
}
