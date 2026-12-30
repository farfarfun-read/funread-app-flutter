import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_contents.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/library_reader.dart';
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/pdf_chapters.dart';
import 'package:funread_app_flutter/photo.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:pdfx/pdfx.dart';

import 'cover_fixture.dart';

class _Document extends Fake implements PdfDocument {
  _Document(this.pagesCount, {this.pixels, this.width = 400});
  final Uint8List? pixels;
  final double width;
  @override
  final int pagesCount;
  @override
  bool isClosed = false;
  final opened = <_Page>[];
  @override
  Future<void> close() async => isClosed = true;
  @override
  Future<PdfPage> getPage(int pageNumber, {bool autoCloseAndroid = false}) async {
    expect(pageNumber, inInclusiveRange(1, pagesCount));
    final page = _Page(pageNumber, pixels, width);
    opened.add(page);
    return page;
  }
}

class _Page extends Fake implements PdfPage {
  _Page(this.pageNumber, this.pixels, this.width);
  final Uint8List? pixels;
  @override
  final int pageNumber;
  @override
  final double width;
  @override
  double get height => 800;
  @override
  bool isClosed = false;
  @override
  Future<void> close() async => isClosed = true;
  @override
  Future<PdfPageImage?> render({
    required double width, required double height, PdfPageImageFormat format = PdfPageImageFormat.jpeg,
    String? backgroundColor, Rect? cropRect, int quality = 100, bool forPrint = false, bool removeTempFile = true,
  }) async {
    expect(backgroundColor, '#FFFFFF');
    expect(width, inInclusiveRange(1, 4096));
    expect(height, inInclusiveRange(1, 4096));
    expect(height, width * 2);
    return _Image(pixels ?? Uint8List.fromList([pageNumber]));
  }
}

class _Image extends Fake implements PdfPageImage {
  _Image(this.bytes);
  @override
  final Uint8List bytes;
}

Future<(Library, Directory, Map, List<Map>)> _book(int pages) async {
  final root = await Directory.systemTemp.createTemp('fr-pdf-');
  addTearDown(() => root.delete(recursive: true));
  final db = await Library.open(root.path, 'zh_CN');
  addTearDown(db.close);
  final path = '${root.path}/books/one/book.pdf';
  await File(path).create(recursive: true);
  await File(path).writeAsString('%PDF-1.5');
  await db.importLocal(path, '画.pdf', pages: pages);
  return (db, root, (await db.book(path))!, await db.directory(path));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('排版和渲染拒绝非法 PDF 尺寸，异常时释放页面', () async {
    for (final width in [0.0, -1.0, double.infinity, double.nan]) {
      final doc = _Document(1, width: width);
      await expectLater(readPdfPage(doc, 0, (page) => page.width), throwsFormatException);
      expect(doc.opened.single.isClosed, isTrue);
      await expectLater(readPdfPage(doc, 1, (page) => page.width), throwsFormatException);
      expect(doc.opened, hasLength(1));
    }
  });

  test('PDF 分段覆盖每个物理页，隐藏标题和显示标题时均可恢复原页码', () {
    for (final total in [1, 9, 10, 11, 20, 23, 103]) {
      for (final visible in [false, true]) {
        final pdf = PdfChapters(total, showTitle: visible);
        expect(pdf.count, (total / 10).ceil());
        for (var page = 0; page < total; page++) {
          final chapter = pdf.chapterOf(page);
          final position = pdf.positionOf(page);
          expect(pdf.pageOf(chapter, position), page);
          expect(pdf.pageOf(chapter, position + 1), page);
          if (page % 10 == 0) expect(position, 0);
        }
        expect(() => pdf.pageOf(pdf.count, 0), throwsFormatException);
        expect(() => pdf.pageOf(0, -1), throwsFormatException);
        expect(() => pdf.pageOf(0, 999), throwsFormatException);
        expect(() => pdf.pageOf(pdf.chapterOf(total), pdf.positionOf(total)), throwsFormatException);
      }
    }
    const pdf = PdfChapters(23);
    expect(pdf.positionOf(22), '分段_2\n'.length + 4);
    expect(pdf.content(2), '<img src="20" >\n<img src="21" >\n<img src="22" >');
  });

  test('WebDAV 进度在 Android 分段与本地页码之间往返，兼容旧版逐页记录并检查边界', () async {
    final (db, _, book, pages) = await _book(23);
    final String path = book['bookUrl'];
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.progress(book, pages[15], 0, now);
    final current = (await db.book(path))!;
    for (final hidden in [true, false]) {
      db.preferences({'readingStyle': {'titleMode': hidden ? 2 : 0}});
      final upload = await db.syncProgress(current, null, preview: true);
      expect(upload.first, 'upload');
      expect(upload[1], isNot(contains(path)));
      final row = jsonDecode(upload[1]) as Map;
      expect(row['durChapterTitle'], '分段_1');
      expect(row['durChapterIndex'], 1);
      expect(row['durChapterPos'], hidden ? 10 : 15);
      expect(await db.syncProgress(current, upload[1], preview: true), ['equal']);
      String remote(int chapter, String? title, int pos) => jsonEncode({
        ...row, 'durChapterIndex': chapter, 'durChapterTitle': title, 'durChapterPos': pos,
        'durChapterTime': now + 1,
      });
      final end = hidden ? 4 : 9;
      for (final invalid in [remote(2, '分段_2', end + 2), remote(2, '分段_1', end),
          remote(0, null, 1), remote(-1, '分段_-1', 0), remote(1, '分段_1', -1)]) {
        await expectLater(db.syncProgress(current, invalid), throwsFormatException);
      }
      final last = remote(2, '分段_2', end);
      expect(await db.syncProgress(current, last, preview: true), ['download', '第 23 页', 0]);
      expect(await db.syncProgress(current, remote(22, '第 23 页', 0), preview: true),
          ['download', '第 23 页', 0]);
      expect((await db.book(path))!['durChapterIndex'], 15);
      if (!hidden) {
        expect(await db.syncProgress(current, last), ['download']);
        await expectLater(db.syncProgress(current, last), throwsFormatException);
        final saved = (await db.book(path))!;
        expect(saved['durChapterIndex'], 22);
        expect(saved['durChapterPos'], 0);
        expect(saved['durChapterTitle'], '第 23 页');
        expect(await db.syncProgress(saved, last), ['equal']);
      }
    }
  });

  test('Web 对齐原版 PDF 分段、图片和进度，数据库继续按物理页恢复', () async {
    final (db, root, book, pages) = await _book(23);
    final web = LibraryWeb(db, root);
    final fields = {'url': [book['bookUrl']], 'index': ['2']};
    Future<dynamic> request(String path, [String body = '']) => web.handle(path, fields, body, null, () => true);
    final chapters = await request('/getChapterList') as List;
    expect(chapters.map((row) => row['title']), ['分段_0', '分段_1', '分段_2']);
    expect(chapters.map((row) => row['url']), ['pdf_0', 'pdf_1', 'pdf_2']);
    expect(chapters.map((row) => row['index']), [0, 1, 2]);
    expect(chapters.map((row) => row['pdfHeadingLength']), [5, 5, 5]);
    db.preferences({'readingStyle': {'titleMode': 2}});
    final hidden = await request('/getChapterList') as List;
    expect(hidden.map((row) => row['pdfHeadingLength']), [0, 0, 0]);
    db.preferences({});
    expect(await request('/getBookContent'), '　　<img src="20" >\n　　<img src="21" >\n　　<img src="22" >');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.progress(book, pages[15], 0, now);
    final saved = (await request('/getBookshelf') as List).single;
    expect(saved['totalChapterNum'], 3);
    expect(saved['latestChapterTitle'], '分段_2');
    expect(saved['durChapterIndex'], 1);
    expect(saved['durChapterTitle'], '分段_1');
    expect(saved['durChapterPos'], 15);
    String progress(int position) => '{"name":"画","author":"","durChapterIndex":2,"durChapterTitle":"分段_2",'
        '"durChapterPos":$position,"durChapterTime":${now + 1}}';
    await expectLater(request('/saveBookProgress', progress(11)), throwsFormatException);
    expect((await db.book(book['bookUrl']))!['durChapterIndex'], 15);
    expect(await request('/saveBookProgress', progress(9)), '');
    final latest = (await db.book(book['bookUrl']))!;
    expect(latest['durChapterIndex'], 22);
    expect(latest['durChapterPos'], 0);
    expect(latest['durChapterTitle'], '第 23 页');
    expect((await db.directory(book['bookUrl'])).length, 23);
  });

  test('Web PDF 图片映射为真实页码并释放句柄，拒绝访问符号链接替换后的文件', () async {
    final (db, root, book, pages) = await _book(23);
    final path = book['bookUrl'] as String;
    final documents = <_Document>[];
    final web = LibraryWeb(db, root, openPdf: (file) async {
      expect(file, path);
      documents.add(_Document(24));
      return documents.last;
    });
    Future<dynamic> request(String route, [String page = '']) => web.handle(route,
        {'url': [path], 'path': [page], 'width': ['65535']}, '', null, () => true);
    expect(await request('/image', '22'), [23]);
    expect(await request('/cover'), [1]);
    for (final invalid in ['-1', '24', '../other', 'file:///private']) {
      await expectLater(request('/image', invalid), throwsFormatException);
    }
    await db.bookmark(pages.last, 0, '末页', '保留');
    final rows = await request('/refreshToc') as List;
    expect(rows.length, 3);
    expect((await db.directory(path)).length, 24);
    expect((await db.marks(book)).single['chapterIndex'], 22);
    expect(documents.every((doc) => doc.isClosed && doc.opened.every((page) => page.isClosed)), isTrue);
    final before = documents.length;
    final target = await File(path).rename('${root.path}/other.pdf');
    await Link(path).create(target.path);
    await expectLater(request('/image', '0'), throwsFormatException);
    await expectLater(request('/refreshToc'), throwsFormatException);
    expect(documents.length, before);
  });

  testWidgets('PDF 目录展示十页分段，选中分段回到首页，书签回到准确页码', (tester) async {
    final (db, _, book, pages) = (await tester.runAsync(() => _book(23)))!;
    await tester.runAsync(() => db.bookmark(pages.last, 0, '末页书签', '画册'));
    (int, int)? selected;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        selected = await chooseChapter(context, db, book, pages, 15);
      }, child: const Text('目录')))));
    Future<void> show() async {
      await tester.tap(find.text('目录'));
      await tester.pumpAndSettle();
      expect(find.text('分段_1'), findsOneWidget);
      expect(find.text('第 16 页'), findsNothing);
    }
    await show();
    await tester.tap(find.text('分段_2'));
    await tester.pumpAndSettle();
    expect(selected, (20, 0));
    await show();
    await tester.tap(find.text('书签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 80 && find.text('末页书签').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('末页书签'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('末页书签'));
    await tester.pumpAndSettle();
    expect(selected, (22, 0));
  });

  testWidgets('PDF 在图文阅读器中翻页、跨分段、添加书签和重开都保持物理页与分段一致', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 820);
    addTearDown(tester.view.reset);
    final (db, _, book, pages) = (await tester.runAsync(() => _book(23)))!;
    final String path = book['bookUrl'];
    await tester.runAsync(() => db.progress(book, pages[9], 0, DateTime.now().millisecondsSinceEpoch));
    final docs = <_Document>[];
    final pixels = coverFixture()['image'] as Uint8List;
    Future<void> open({Map style = const {}}) => tester.pumpWidget(MaterialApp(
      key: UniqueKey(), home: LibraryReader(
        library: db, url: path, recordTime: false, fontSize: 20, dark: false, style: {'animation': 0, ...style},
        onStyle: (_) {}, onFontSize: (_) {}, openPdf: (file) async {
          expect(file, path);
          docs.add(_Document(23, pixels: pixels));
          return docs.last;
        },
      ),
    ));
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 160 && !ready(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }
    Future<void> page(int n, {int heading = 0, bool spread = false}) async {
      await until(() => find.byWidgetPredicate((w) => w is PhotoPanel && w.label == '第 $n 页').evaluate().isNotEmpty);
      final pages = tester.widget<ReadingPages>(find.byType(ReadingPages));
      final columns = spread ? 2 : 1;
      expect(pages.page, ((n - 1) % 10 + heading) ~/ columns);
      expect(pages.starts.length, (((n > 20 ? 3 : 10) + heading) / columns).ceil());
      final saved = await tester.runAsync(() => db.book(path));
      expect(saved!['durChapterIndex'], n - 1);
      expect(saved['durChapterPos'], 0);
    }
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await open();
    await page(10);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await page(11);
    expect(find.text('分段_1', findRichText: true), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await page(12);
    expect(tester.getTopLeft(find.byType(PhotoPanel)).dy, tester.getTopLeft(find.byType(ReadingPages)).dy);
    await tap(find.byType(ReadingPages));
    expect(find.byTooltip('设置编码'), findsOneWidget);
    expect(find.byTooltip('TXT 目录规则'), findsNothing);
    expect(find.byTooltip('添加书签'), findsNothing);
    await tap(find.byTooltip('章节操作'));
    await tap(find.text('添加书签'));
    expect(find.text('第 12 页'), findsOneWidget);
    await tap(find.text('确认'));
    await until(() => find.byType(TextFormField).evaluate().isEmpty);
    expect(find.text('目录').hitTestable(), findsOneWidget);
    final mark = (await tester.runAsync(() => db.marks(book)))!.single;
    expect(mark['chapterIndex'], 11);
    expect(mark['bookText'], '第 12 页');
    await tap(find.byTooltip('设置编码'));
    expect(find.text('charset'), findsOneWidget);
    await tap(find.byType(TextField));
    expect(find.text('UTF-8').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('GBK'));
    await tester.pumpAndSettle();
    await tap(find.text('GBK').hitTestable());
    await tester.tap(find.text('确定'));
    await tester.pump();
    await until(() => find.byType(CircularProgressIndicator).evaluate().isEmpty);
    await page(12);
    expect((await tester.runAsync(() => db.book(path)))!['charset'], 'GBK');
    expect((await tester.runAsync(() => db.marks(book)))!.single, mark);
    expect(await tester.runAsync(() => File(path).readAsString()), '%PDF-1.5');
    await tap(find.byType(ReadingPages));
    await tap(find.byTooltip('设置编码'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'GBK');
    await tap(find.text('取消'));
    for (final hidden in [true, false]) {
      db.preferences({'readingStyle': {'titleMode': hidden ? 2 : 0}});
      final groups = (await tester.runAsync(db.allBookmarks))!;
      final row = groups.single['entries'].single;
      expect(row['chapterName'], '分段_1');
      expect(row['chapterIndex'], 1);
      expect(row['chapterPos'], hidden ? 2 : 7);
      expect(row['time'], mark['time']);
    }
    await open();
    await page(12);
    await tap(find.byType(ReadingPages));
    await tap(find.text('目录'));
    await until(() => find.text('分段_2').evaluate().isNotEmpty);
    await tester.tap(find.text('分段_2'));
    await page(21);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await page(20);
    await tap(find.byType(ReadingPages));
    await tap(find.text('目录'));
    await until(() => find.text('书签').evaluate().isNotEmpty);
    await tester.tap(find.text('书签'));
    await until(() => find.text('第 12 页').evaluate().isNotEmpty);
    await tester.tap(find.text('第 12 页'));
    await page(12);
    await tester.runAsync(() => db.bookImageStyle(book, 'SINGLE'));
    await open();
    await page(12, heading: 1);
    await open(style: const {'titleMode': 2, 'previewImageByClick': true});
    await page(12);
    await until(() => find.byType(Image).evaluate().isNotEmpty);
    await tester.tap(find.byType(PhotoPanel));
    await until(() => find.byWidgetPredicate((w) => w is PhotoPanel && w.label == '插图预览').evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await page(12);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await page(13);
    tester.view.physicalSize = const Size(820, 400);
    await open(style: const {'titleMode': 2, 'doubleHorizontalPage': '2'});
    await page(13, spread: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await page(15, spread: true);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(docs.every((doc) => doc.isClosed && doc.opened.every((page) => page.isClosed)), isTrue);
  });
}
