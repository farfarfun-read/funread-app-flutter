import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/export_files.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_offline.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TXT 图片按原行和网址区分，EPUB 支持同名图、相邻图、缺图、内嵌重导及分卷', () async {
    final root = await Directory.systemTemp.createTemp('export-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const source = {'bookSourceUrl': 'https://a.test', 'bookSourceName': '本地测试'};
    await db.importSources(false, false, [source]);
    final saved = await db.source(false, 'https://a.test');
    const book = {
      'origin': 'https://a.test', 'bookUrl': 'sample', 'tocUrl': 'chapters',
      'name': '青山', 'author': '作者：李 著', 'intro': '<p>云海</p>',
    };
    await db.onlineBook(book, [
      for (var i = 1; i <= 3; i++)
        {'title': '第$i章', 'url': 'page$i', 'volume': false, 'vip': false, 'pay': false},
    ], saved['lastUpdateTime']);
    final chapters = await db.directory('sample');
    const first = 'https://a.test/a/leaf.png?sig=one';
    const second = 'https://a.test/b/leaf.png?sig=two';
    const missing = 'https://a.test/unknown';
    const id = '01234567-0000-0000-0000-123456789ab';
    const pages = [
      ChapterContent('第1章\n😀雪\n甲&乙', [first, second, missing], [6, 6, 8]),
      ChapterContent('第2章\n\n月', [second], [4]),
      ChapterContent('第3章\n末尾', [missing], [6]),
    ];
    for (final (i, page) in pages.indexed) {
      await db.cacheText(saved, chapters[i], page);
      if (i == 2) continue;
      final stage = await Directory('${root.path}/media/$id$i').create(recursive: true);
      for (final (j, link) in page.images.indexed) {
        if (link != missing) await File('${stage.path}/$j').writeAsString(link == first ? 'A' : 'B');
      }
      await db.cacheMedia(saved, chapters[i], jsonEncode(['$id$i', page.images.length, false]), page: page);
    }
    final plain = await exportBook(db, book, chapters, false);
    expect(await File(plain.path).parent.list().length, 1);
    final text = await plain.readAsString();
    expect(text, startsWith('青山\n作者：李\n简介：\n'));
    expect(text, contains('云海'));
    expect(text, contains('第1章\n　　😀雪\n　　甲&乙\n\n第2章\n　　月'));
    expect(text, endsWith('第3章\n　　末尾'));
    expect(text, isNot(contains('sig=')));
    db.preferences({'readingStyle': {'indent': 0}});
    db.exportLabels = {'author_show': 'Author: %s', 'intro_show': 'Description:%s'};
    final translated = await exportBook(db, book, chapters, false);
    expect(await translated.readAsString(), startsWith('青山\nAuthor: 李\nDescription:\n'));
    expect(await translated.readAsString(), endsWith('第3章\n末尾'));
    db.exportLabels = const {};
    db.preferences(androidPreferences(androidConfig({
      'exportPictureFile': true, 'enableCustomExport': true, 'exportType': 1,
      'webDavCacheBackup': true, 'parallelExportBook': true,
    })));
    expect(db.exportPictureFile, isTrue);
    expect(db.enableCustomExport, isTrue);
    expect(db.exportType, 'EPUB');
    expect(db.exportToWebDav, isTrue);
    expect(db.parallelExportBook, isTrue);
    expect(portableSettings({'exportBookPath': 'content://provider/tree/root', 'exportType': 9}), isEmpty);
    final txt = await exportBook(db, book, chapters, false);
    expect(await txt.readAsString(), text);
    final destination = await Directory('${root.path}/out').create();
    await saveBookExport(File(txt.path), destination.uri);
    final images = '${destination.path}/青山_作者：李 著/images';
    expect(await File('$images/第1章/1-7f963838844b48af.jpg').readAsString(), 'A');
    expect(await File('$images/第1章/1-8059d20fb3b528f1.jpg').readAsString(), 'B');
    expect(await File('$images/第2章/1-8059d20fb3b528f1.jpg').readAsString(), 'B');
    expect(await Directory('$images/第3章').exists(), isFalse);
    await expectLater(saveBookExport(File(txt.path), destination.uri), throwsA(isA<FileSystemException>()));
    expect(await File('${destination.path}/${txt.name}').readAsString(), text);

    db.preferences({'parallelExportBook': true});
    final exported = await exportBook(db, book, chapters, true);
    final url = await importPrivateBook(db, root, exported.name, exported.saveTo);
    final list = await db.directory(url);
    expect(list.map((entry) => entry['title']), ['封面', '内容简介', '第1章', '第2章', '第3章']);
    final body = await db.chapterPage(list[2]);
    expect(body.text, contains('甲&乙'));
    expect(body.images, ['OEBPS/Images/7f963838844b48af.png', 'OEBPS/Images/8059d20fb3b528f1.png']);
    expect(body.anchors.first, body.anchors.last);
    expect(utf8.decode(await db.epubImage(url, body.images.first)), 'A');
    expect(utf8.decode(await db.epubImage(url, body.images.last)), 'B');
    expect((await db.chapterPage(list[3])).images, [body.images.last]);
    expect((await db.chapterPage(list.last)).images, isEmpty);
    final split = await exportBook(db, (await db.book(url))!, [list[2]], true, volume: 2);
    // A volume keeps the original title and author. Import it on a fresh shelf.
    final otherRoot = await root.createTemp('second-shelf');
    final other = await Library.open(otherRoot.path, 'zh_CN');
    addTearDown(other.close);
    final local = await importPrivateBook(other, otherRoot, split.name, split.saveTo);
    final localList = await other.directory(local);
    expect(localList.last['title'], '第1章');
    final embedded = await other.chapterPage(localList.last);
    expect(embedded.images, hasLength(2));
    expect(utf8.decode(await other.epubImage(local, embedded.images.last)), 'B');

    await expectLater(importPrivateBook(db, root, split.name, split.saveTo), throwsFormatException);
    final stages = Directory('${root.path}/exports');
    final count = await stages.list().length;
    final target = File('${root.path}/media/${id}0/0');
    await target.delete();
    await Link(target.path).create(plain.path);
    await expectLater(exportBook(db, book, chapters, true), throwsFormatException);
    expect(await stages.list().length, count);
    await db.cacheText(saved, chapters.last, const ChapterContent('第3章'));
    db.exportNoChapterName = true;
    final trimmed = await exportBook(db, book, [chapters.last], false);
    expect(await trimmed.readAsString(), isNot(contains('第3章')));
    await db.keepTitle(chapters.last, true);
    final kept = await exportBook(db, book, [chapters.last], false);
    expect(await kept.readAsString(), contains('第3章'));
  });

  test('外部 EPUB 模板以目录顺序插入公用页，保留资源和正文，拒绝越界文件及空模板', () async {
    final root = await Directory.systemTemp.createTemp('custom-epub-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final url = await importPrivateBook(db, root, '霜.txt', (path) async {
      await File(path).writeAsString('第一章\n旧桥。');
    });
    final book = {...(await db.book(url))!, 'author': '作者：李 著', 'intro': '<p>白露</p>',
      'kind': '甲&乙', 'wordCount': '九千字'};
    final chapters = await db.directory(url);
    final out = await root.createTemp('out-');
    expect(await epubDirectoryAssets(out.uri), isNull);
    final assets = '${out.path}/Asset';
    final text = await Directory('$assets/Text').create(recursive: true);
    final chapter = await File('${text.path}/chapter.XHTML').writeAsString(
      '<html><body><h1>正文 {title}</h1>{content}</body></html>');
    await File('${text.path}/z.html').writeAsString('<html><body>{kind} {wordCount} {intro}</body></html>');
    await File('${text.path}/a.xhtml').writeAsString(
      '<html><body>{name} {author}<img src="../Images/logo.png"/></body></html>');
    final logo = await File('$assets/Images/logo.png').create(recursive: true);
    await logo.writeAsBytes([1, 2, 3]);
    await File('$assets/secret.txt').writeAsString('private');
    final template = (await epubDirectoryAssets(out.uri))!;
    expect(template, hasLength(4));
    final file = await exportBook(db, book, chapters, true, assets: template);
    final epub = await importPrivateBook(db, root, file.name, file.saveTo);
    final list = await db.directory(epub);
    expect(list.map((entry) => entry['title']), ['a', 'z', '第一章']);
    final first = await db.chapterPage(list.first);
    expect(first.text, contains('霜 李'));
    expect(await db.epubImage(epub, first.images.single), [1, 2, 3]);
    final second = await db.chapterPage(list[1]);
    expect(second.text, contains('甲&乙 九千字'));
    expect(second.text, contains('白露'));
    expect((await db.chapterPage(list.last)).text, contains('旧桥。'));
    await chapter.writeAsString('<body>No content</body>');
    await expectLater(exportBook(db, book, chapters, true, assets: await epubDirectoryAssets(out.uri)),
        throwsFormatException);
    await Link('${text.path}/outside.html').create(url);
    await expectLater(epubDirectoryAssets(out.uri), throwsA(isA<FileSystemException>()));
  });

  test('导出目录中的链接和同名图不能覆盖目标文件', () async {
    final root = await Directory.systemTemp.createTemp('export-');
    addTearDown(() => root.delete(recursive: true));
    final stage = await Directory('${root.path}/exports/share-test').create(recursive: true);
    final text = await File('${stage.path}/山.txt').writeAsString('山');
    await File('${stage.path}/山_李/images/第一章/0-x.jpg').create(recursive: true);
    final out = await Directory('${root.path}/out').create();
    final external = await Directory('${root.path}/external').create();
    final link = await Link('${out.path}/山_李').create(external.path);
    await expectLater(saveBookExport(text, out.uri), throwsA(isA<FileSystemException>()));
    expect(await external.list().length, 0);
    expect(await File('${out.path}/山.txt').exists(), isFalse);
    await link.delete();
    final old = await File('${out.path}/山_李/images/第一章/0-x.jpg').create(recursive: true);
    await old.writeAsString('保留');
    await expectLater(saveBookExport(text, out.uri), throwsA(isA<FileSystemException>()));
    expect(await old.readAsString(), '保留');
    expect(await File('${out.path}/山.txt').exists(), isFalse);
  });
}
