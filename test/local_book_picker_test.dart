import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/document_tree.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/local_book_files.dart';
import 'package:funread_app_flutter/local_book_import.dart';

import 'archive_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root, folder;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('funread-local-files-');
    folder = await Directory('${root.path}/本地').create();
    await Directory('${folder.path}/子目录').create();
    await File('${folder.path}/子目录/甲-夜.txt').writeAsBytes([0xd6, 0xd0, 0xce, 0xc4]);
    await File('${folder.path}/卷10.txt').writeAsString('内容更多');
    await File('${folder.path}/卷2.txt').writeAsString('内容');
    await File('${folder.path}/卷10.txt').setLastModified(DateTime(2021, 12, 2, 6, 4));
    await File('${folder.path}/卷2.txt').setLastModified(DateTime(2022, 6, 5, 16, 40));
    await File('${folder.path}/.隐藏.EPUB').writeAsString('隐藏');
    await File('${folder.path}/笔记.ini').writeAsString('配置');
    await Link('${folder.path}/符号链接.txt').create('${folder.path}/卷10.txt');
    await Link('${folder.path}/子目录/循环').create(folder.path);
  });
  tearDown(() => root.delete(recursive: true));

  test('列目录过滤隐藏文件，扫描递归但忽略链接，比较分段的数字长度和文件属性', () async {
    Future<List<StorageDocument>> files({bool scan = false}) =>
        localBookFiles(folder.uri, scan: scan).expand((items) => items).toList();
    final rows = await files();
    List<String> names(int sort) =>
        (rows..sort((a, b) => compareBookFiles(a, b, sort))).map((row) => row.name).toList();
    expect(names(0), ['子目录', '卷2.txt', '卷10.txt']);
    expect(names(1), ['子目录', '卷10.txt', '卷2.txt']);
    expect(names(2), ['子目录', '卷2.txt', '卷10.txt']);
    expect(bookFileDate(rows.last.modified), '2021/12/02 06:04');
    expect([0, 1023, 1024, 1536, 1048576].map(bookFileSize), ['0', '1,023 b', '1 kb', '1.5 kb', '1 M']);
    expect([1152, 1408].map(bookFileSize), ['1.12 kb', '1.38 kb']);
    expect(['卷10-2', '卷01', '卷10-11', '卷2']..sort(compareBookNames), ['卷2', '卷01', '卷10-2', '卷10-11']);
    expect(
      (await files(scan: true)).map((item) => item.name),
      unorderedEquals(['甲-夜.txt', '卷2.txt', '卷10.txt', '.隐藏.EPUB']),
    );
    expect(['folder/a.txt', 'a\\b.epub', 'a\u0000b.txt', 'book.txt.ini'].any(bookFilename), isFalse);
    expect(['目录.7Z', 'a.epUB', 'b.UMD', 'c.azw3'].every(bookFilename), isTrue);
  });

  test('删除前验证所有选项，拒绝已改写的文件、目录和链接，复制后仅删除原件', () async {
    final rows = await localBookFiles(folder.uri).first;
    final first = rows.firstWhere((item) => item.name == '卷2.txt');
    final other = rows.firstWhere((item) => item.name == '卷10.txt');
    final nested = rows.firstWhere((item) => item.folder);
    final target = File('${root.path}/copy.txt');
    await copyLocalBook(first, target.path);
    await expectLater(deleteDocuments([nested]), throwsA(isA<FileSystemException>()));
    await File.fromUri(other.uri).writeAsString('变化');
    await expectLater(deleteDocuments([first, other]), throwsA(isA<FileSystemException>()));
    await expectLater(copyLocalBook(other, target.path), throwsA(isA<FileSystemException>()));
    expect(await File.fromUri(first.uri).exists(), isTrue);
    await File.fromUri(other.uri).delete();
    await Link.fromUri(other.uri).create(File.fromUri(first.uri).path);
    await expectLater(deleteDocuments([other]), throwsA(isA<FileSystemException>()));
    await expectLater(copyLocalBook(other, target.path), throwsA(isA<FileSystemException>()));
    await deleteDocuments([first]);
    expect(await File.fromUri(first.uri).exists(), isFalse);
    expect(await Link.fromUri(other.uri).exists(), isTrue);
    expect(await target.readAsString(), '内容');
  });

  testWidgets('失效目录可重选，手动路径成功列出后仅在本机记住目录', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final saved = <String, Object>{};
    await tester.pumpWidget(
      MaterialApp(
        home: LocalBookImport(
          db: db,
          directory: root,
          folder: Directory('${root.path}/失效').uri,
          colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
          open: (_) async {},
          save: (key, value) async {
            saved[key] = value;
          },
          pickGroups: (_) async => null,
          archive: (_, _, _, _) async => false,
        ),
      ),
    );
    await waitForPicker(tester, '手动输入');
    await tester.pumpAndSettle();
    expect(find.text('系统文件选择器'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.tap(find.text('手动输入'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, folder.path);
    await tester.tap(find.text('确定'));
    await waitForPicker(tester, '卷10.txt');
    expect(saved, {'importBookPath': folder.uri.toString()});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('进入文件夹和返回、筛选选择、排序、扫描、指定编码及分组、打开已入架书籍', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final id = (await tester.runAsync(() async {
      await db.saveGroup(null, '选读', 0, true, null);
      return (await db.groups(all: true)).firstWhere((group) => group['groupName'] == '选读')['groupId'] as int;
    }))!;
    final options = <String, Object>{};
    String? opened;
    final masks = <int>[];
    await tester.binding.setSurfaceSize(const Size(380, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: LocalBookImport(
          db: db,
          directory: root,
          folder: folder.uri,
          colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
          open: (url) async {
            opened = url;
          },
          save: (key, value) async {
            options[key] = value;
            db.preferences(options);
          },
          pickGroups: (mask) async {
            masks.add(mask);
            return {id: '选读'};
          },
          archive: (_, _, _, _) async => false,
        ),
      ),
    );

    Future<void> waitFor(String text) => waitForPicker(tester, text);
    Future<void> menu(String tip, String item) async {
      await tester.tap(find.byTooltip(tip));
      await tester.pumpAndSettle();
      await tester.tap(tip == '排序' ? find.widgetWithText(CheckedPopupMenuItem<int>, item) : find.text(item));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    double y(String value) => tester.getTopLeft(find.text(value)).dy;
    await waitFor('子目录');
    expect(y('子目录'), lessThan(y('卷2.txt')));
    expect(y('卷2.txt'), lessThan(y('卷10.txt')));
    await tester.tap(find.text('子目录'));
    await waitFor('甲-夜.txt');
    expect(find.text('本地/子目录/'), findsOneWidget);
    await tester.tap(find.text('上级'));
    await waitFor('卷2.txt');
    await menu('排序', '大小排序');
    expect(y('卷2.txt'), greaterThan(y('卷10.txt')));
    expect(db.localBookImportSort, 1);
    await menu('排序', '时间排序');
    expect(y('卷2.txt'), lessThan(y('卷10.txt')));
    expect(options['localBookImportSort'], 2);
    await tester.tap(find.text('卷2.txt'));
    await tester.pump();
    expect(find.text('全选（1/2）'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    expect(find.text('全选（0/1）'), findsOneWidget);
    await tester.tap(find.text('全选（0/1）'));
    await tester.pump();
    await menu('更多', '删除');
    await tester.pumpAndSettle();
    expect(find.textContaining('永久删除选中的 1 个原文件？\n卷10.txt'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    await menu('更多选项', '智能扫描');
    await waitFor('甲-夜.txt');
    expect(find.text('子目录'), findsNothing);
    expect(find.text('符号链接.txt'), findsNothing);
    expect(find.text('全选（0/4）'), findsOneWidget);
    await menu('更多选项', '导入文件名');
    await tester.pumpAndSettle();
    const rule = 'var [author, name] = src.split("-")';
    await tester.enterText(find.byType(TextFormField), rule);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(options['bookImportFileName'], rule);
    await menu('更多选项', '设置编码');
    await tester.pumpAndSettle();
    await tester.tap(find.text('GBK'));
    await tester.pumpAndSettle();
    await menu('更多选项', '设置分组');
    expect(masks, [0]);
    await tester.tap(find.text('甲-夜.txt'));
    await tester.pump();
    await tester.tap(find.text('放入书架'));
    await waitFor('添加书架成功');
    expect(find.text('全选（0/3）'), findsOneWidget);
    final book = (await tester.runAsync(() async => (await db.books()).single))!;
    expect([book['name'], book['author'], book['charset'], book['group']], ['夜', '甲', 'GBK', id]);
    await tester.tap(find.text('甲-夜.txt'));
    await tester.pump();
    expect(opened, book['bookUrl']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('恢复后直接关联所选文件，同名时区分作者，取消不改进度，重开使用私有副本', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final pending = (await tester.runAsync(() async {
      // Android bookshelf.json: two 卷2.txt books by 甲 and 乙, bookmark.json: one mark by 乙.
      final backup = await File('${root.path}/backups/android/backup.zip').create(recursive: true);
      await backup.writeAsBytes(base64Decode(
          'UEsDBBQAAAAIAAAAIQC5lJVPZgAAAOcAAAAOAAAAYm9va3NoZWxmLmpzb26LrlbKL8pMz8xTslLKyU+OT8rPz1bSgYr5Jeam'
          'AsWf9m430iupKAGK58FFnuzqAfITS0sy8ouAIs+nbAJyU0qLnDMSC0pSizzzUlIrlKwMkMUC8ouVrAxrdahk5ZOdM4mz0qg2'
          'FgBQSwMEFAAAAAgAAAAhAGnFrg9qAAAAiwAAAA0AAABib29rbWFyay5qc29ui65WSsrPz/ZLzE1VslJ62rv9ya4eJR2wmGNp'
          'SUZ+EVD0yc6ZQKGSTJAScx2l5IzEgpLUIs+8lNQKJSsDuEBAfrGSlSGcCzXy2drFz6a1Q40MSa0oAVmzbidQIDk/ryQ1D8R/'
          'PnWmUm0sAFBLAQIUAxQAAAAIAAAAIQC5lJVPZgAAAOcAAAAOAAAAAAAAAAAAAACAAQAAAABib29rc2hlbGYuanNvblBLAQIU'
          'AxQAAAAIAAAAIQBpxa4PagAAAIsAAAANAAAAAAAAAAAAAACAAZIAAABib29rbWFyay5qc29uUEsFBgAAAAACAAIAdwAAACcB'
          'AAAAAA=='));
      expect((await db.restore(backup.path))['androidLocalPending'], 2);
      return await db.books();
    }))!;
    expect(pending.map((row) => row['bookUrl']), everyElement(startsWith('pending-local:')));
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(home: LocalBookImport(
      db: db, directory: root, folder: folder.uri,
      colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
      open: (url) async => opened.add(url), save: (_, _) async {}, pickGroups: (_) async => null,
      archive: (_, _, _, _) async => fail('普通文件不调用解压'),
    )));
    Future<void> choose() async {
      await waitForPicker(tester, '卷2.txt');
      await tester.tap(find.text('卷2.txt'));
      await tester.pumpAndSettle();
      expect(find.text('甲'), findsOneWidget);
      await tester.tap(find.text('乙'));
      await tester.pump();
    }
    for (final answer in ['否', '确定']) {
      await choose();
      await waitForPicker(tester, '提醒');
      await tester.pumpAndSettle();
      expect(find.textContaining('将「卷2.txt」关联到《卷二》（乙）'), findsOneWidget);
      expect(opened, isEmpty);
      expect(await tester.runAsync(db.books), pending);
      await tester.tap(find.text(answer));
      await tester.pump();
    }
    await waitForPicker(tester, '卷2.txt');
    await tester.runAsync(() async {
      final rows = await db.books();
      final book = rows.singleWhere((row) => row['author'] == '乙');
      expect(book['bookUrl'], opened.single);
      expect(book['durChapterPos'], 2);
      expect((await db.marks(book)).single['content'], '留');
      expect(rows.singleWhere((row) => row['author'] == '甲'), pending.singleWhere((row) => row['author'] == '甲'));
      expect(await File(opened.single).readAsString(), '内容');
      await File('${folder.path}/卷2.txt').writeAsString('新的内容');
    });
    await choose();
    await waitForPicker(tester, '卷2.txt');
    expect(find.text('提醒'), findsNothing);
    expect(opened, [opened.first, opened.first]);
    expect(await tester.runAsync(() => File(opened.first).readAsString()), '内容');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('打开已入架压缩包可恢复缺失条目，取消保留原书和文件，只导入精确选择的条目', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const archive = '选集.zip';
    final file = File('${folder.path}/$archive');
    final shelf = ArchiveLibrary(db);
    final (url, group) = (await tester.runAsync(() async {
      await file.writeAsString('本地压缩包');
      await db.saveGroup(null, '选读', 0, true, null);
      final group = (await db.groups(all: true)).firstWhere((row) => row['groupName'] == '选读')['groupId'] as int;
      final url = await importPrivateBook(db, root, '山海.txt', (path) async {
        await File(path).writeAsString('原版正文');
      }, archiveName: archive);
      return (url, group);
    }))!;
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(home: LocalBookImport(
      db: shelf, directory: root, folder: folder.uri, initialGroups: {group: '选读'},
      colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
      open: (url) async => opened.add(url), save: (_, _) async {}, pickGroups: (_) async => null,
      archive: (_, _, _, _) async => fail('不能批量导入'),
    )));
    Future<void> choose(String name) async {
      await waitForPicker(tester, archive);
      await tester.tap(find.text(archive));
      await waitForPicker(tester, '开始阅读');
      await tester.pumpAndSettle();
      expect(find.text('旧子夜.txt'), findsOneWidget);
      await tester.tap(find.text(name));
      await tester.pump();
    }
    Future<void> confirm(String answer) async {
      await choose('子夜.txt');
      await waitForPicker(tester, '未在书架上找到所选书籍, 是否重新导入？');
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pump();
      await waitForPicker(tester, archive);
    }
    await choose('山海.txt');
    await waitForPicker(tester, archive);
    expect(opened, [url]);
    await confirm('否');
    expect(opened, [url]);
    expect(await tester.runAsync(db.books), hasLength(1));
    await confirm('确定');
    expect(opened, hasLength(2));
    final current = opened.last;
    await tester.runAsync(() async {
      final book = (await db.book(current))!;
      expect([book['originName'], book['group'], bookArchiveName(book)], ['子夜.txt', group, archive]);
      expect(await File(current).readAsString(), '第一章\n子夜.txt 的正文');
      expect(await File(url).readAsString(), '原版正文');
      expect(await file.readAsString(), '本地压缩包');
      expect(await Directory('${root.path}/books').list().length, 2);
      expect(await db.books(), hasLength(2));
    });
    shelf.files = ['子夜.txt'];
    await tester.tap(find.text(archive));
    await tester.pump();
    await waitForPicker(tester, archive);
    expect(opened, [url, current, current]);
    expect(find.text('开始阅读'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从旧版书架恢复的压缩包条目需要确认关联，保留作者和章节位置', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const archive = '选集.zip';
    final shelf = ArchiveLibrary(db)..files = ['山海.txt'];
    final pending = (await tester.runAsync(() async {
      // Android bookshelf.json only, loc_book::选集.zip / 山海.txt, author 林舟, position 2.
      final backup = await File('${root.path}/backups/android/backup.zip').create(recursive: true);
      await backup.writeAsBytes(base64Decode(
          'UEsDBBQAAAAIAAAAIQDM4Ol/jQAAAK0AAAAOAAAAYm9va3NoZWxmLmpzb26LrlbKL8pMz8xTslLKyU+OT8rPz7ayetnQ+XJ2'
          'm15VZoGSDlTeLzE3Fajm6caNz7Zu1yupKAHK5CGLAfmJpSUZ+UVAkWfzpr/omA8USSktcs5ILChJLfLMS0mtULIyQBYLyC9W'
          'sjLSUSpKTUxxzs9Ly0xXsqpWKi7IySzxyc9Lh6pSskpLzClOra2NBQBQSwECFAMUAAAACAAAACEAzODpf40AAACtAAAADgAA'
          'AAAAAAAAAAAAgAEAAAAAYm9va3NoZWxmLmpzb25QSwUGAAAAAAEAAQA8AAAAuQAAAAAA'));
      expect((await db.restore(backup.path))['androidLocalPending'], 1);
      await File('${folder.path}/$archive').writeAsString('本地压缩包');
      return (await db.books()).single;
    }))!;
    expect(pending['bookUrl'], startsWith('pending-local:'));
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(home: LocalBookImport(
      db: shelf, directory: root, folder: folder.uri,
      colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
      open: (url) async => opened.add(url), save: (_, _) async {}, pickGroups: (_) async => null,
      archive: (_, _, _, _) async => fail('不能重复添加书籍'),
    )));
    for (final answer in ['否', '确定']) {
      await waitForPicker(tester, archive);
      expect((await tester.runAsync(db.books))!.single, pending);
      await tester.tap(find.text(archive));
      await waitForPicker(tester, '提醒');
      await tester.pumpAndSettle();
      expect(find.textContaining('将「山海.txt」关联到《山海》'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text(answer));
      await tester.pump();
    }
    await waitForPicker(tester, archive);
    await tester.runAsync(() async {
      final book = (await db.books()).single;
      expect(book['bookUrl'], opened.single);
      expect([book['author'], book['durChapterPos'], bookArchiveName(book)], ['林舟', 2, archive]);
      expect(await File(opened.single).readAsString(), '第一章\n山海.txt 的正文');
      expect(await Directory('${root.path}/books').list().length, 1);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('压缩包无法解码时可从书架中选择已有副本，拒绝存入外部路径', (tester) async {
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const archive = '合集.ZIP';
    final urls = <String, String>{};
    await tester.runAsync(() async {
      await File('${folder.path}/$archive').writeAsString('文件名匹配');
      Future<void> write(String path) async {
        await File(path).writeAsString('正文');
      }

      await expectLater(importPrivateBook(db, root, '未入架.txt', write, archiveName: '../越界.zip'), throwsFormatException);
      for (final name in ['山海', '子夜']) {
        urls[name] = await importPrivateBook(db, root, '$name.txt', write, archiveName: archive);
      }
      expect((await db.books()).map(bookArchiveName), [archive, archive]);
    });
    expect(bookArchiveName({'origin': 'loc_book::旧版.rar'}), '旧版.rar');
    expect(bookArchiveName({'readConfig': '{"archiveName":"../越界.zip"}'}), isNull);
    expect(bookArchiveName({'readConfig': '{'}), isNull);
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: LocalBookImport(
          db: db,
          directory: root,
          folder: folder.uri,
          colors: const {'primary': 0xff000000, 'accent': 0xff008800, 'background': 0xffffffff, 'text': 0xff222222},
          open: (url) async {
            opened = url;
          },
          save: (_, _) async {},
          pickGroups: (_) async => null,
          archive: (_, _, _, _) async => false,
        ),
      ),
    );
    await waitForPicker(tester, archive);
    expect(find.text('全选（0/2）'), findsOneWidget);
    await tester.tap(find.text(archive));
    await waitForPicker(tester, '山海');
    await tester.pumpAndSettle();
    expect(find.text('山海'), findsOneWidget);
    await tester.tap(find.text('子夜'));
    await tester.pump();
    await waitForPicker(tester, archive);
    expect(opened, urls['子夜']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
