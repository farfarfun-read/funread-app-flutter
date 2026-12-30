import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_contents.dart';
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/pdf_chapters.dart';
import 'package:pdfx/pdfx.dart';

class _Document extends Fake implements PdfDocument {
  _Document(this.pagesCount);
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
    final page = _Page(pageNumber);
    opened.add(page);
    return page;
  }
}

class _Page extends Fake implements PdfPage {
  _Page(this.pageNumber);
  @override
  final int pageNumber;
  @override
  double get width => 400;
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
    return _Image(pageNumber);
  }
}

class _Image extends Fake implements PdfPageImage {
  _Image(int page) : bytes = Uint8List.fromList([page]);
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
}
