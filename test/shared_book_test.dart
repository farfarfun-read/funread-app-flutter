import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/export_files.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_home.dart';

void main() {
  test('用提供方显示名区分数字 URI，保留无扩展名识别并拒绝路径和伪装扩展名', () {
    final file = Uri.parse('content://media/external_primary/downloads/42');
    expect(sharedFilename(file, '书籍.txt'), '书籍.txt');
    expect(sharedFilename(file, 'funread-shared.pdf'), 'funread-shared.pdf');
    expect(sharedFilename(file, '  画册.PDF  '), '画册.PDF');
    expect(sharedFilename(file, '画册'), '画册');
    expect(sharedFilename(file, '书源.json.zip'), '书源.json.zip');
    expect(sharedFilename(Uri.parse('content://provider/document/primary%3ABooks%2F书.epub'), null), '书.epub');
    for (final untrusted in [null, '', '.', '..', '../其他.pdf', r'文件\其他.txt', '换\n行.txt',
             'a\u0000.txt', 'a\u202e.exe.pdf', 'exe.apk', 'a' * 513]) {
      expect(sharedFilename(file, untrusted), '书籍');
    }
  });

  test('从其它应用打开书籍的保存目录只在本机迁移，忽略文件和无效授权', () {
    const key = 'defaultBookTreeUri';
    for (final path in ['content://provider/tree/primary%3ABooks%2Fbooks', 'file:///sdcard/Books/']) {
      final xml = '<map><string name="$key">$path</string></map>';
      expect(androidPreferences(xml, local: true)[key], path);
      expect(androidPreferences(xml), isNot(contains(key)));
      expect(portableSettings({key: path}), isEmpty);
      expect(androidConfig({key: path}), isNot(contains(key)));
    }
    for (final invalid in [
      null, '', 3, 'https://example.com/', 'content://provider/document/doc', 'content://provider/tree/',
      'content://user@provider/tree/primary', 'content:///tree/id', 'file://remote/Books/',
      'file:///Books%2Fhidden/', 'file:///Books%00/', 'file:///Books/?extra=yes', 'file:///Books%FF/',
    ]) {
      expect(savedBookFolder(invalid), isNull, reason: '$invalid');
    }
  });

  test('允许应用书库根目录使用系统别名，库内路径和文件仍不能是链接', () async {
    final root = await Directory.systemTemp.createTemp('funread-library-');
    addTearDown(() => root.delete(recursive: true));
    final data = await Directory('${root.path}/data').create();
    final alias = await Link('${root.path}/user').create(data.path);
    final library = Directory('${alias.path}/databases');
    final folder = await Directory('${library.path}/books/private').create(recursive: true);
    final text = await File('${folder.path}/book.txt').writeAsString('原件');
    final destination = await Directory('${root.path}/out').create();
    await saveSharedBook(text, '另存.txt', destination.uri, library: library);
    expect(await File('${destination.path}/另存.txt').readAsString(), '原件');
    final file = await Link('${folder.path}/other.txt').create(text.path);
    final directory = await Link('${folder.parent.path}/linked').create(folder.path);
    for (final denied in [file.path, '${directory.path}/book.txt', '${destination.path}/另存.txt']) {
      await expectLater(saveSharedBook(File(denied), '其他.txt', destination.uri, library: library),
          throwsA(isA<FileSystemException>()));
    }
    expect(await destination.list().length, 1);
  });

  test('只复制所选原件，保留同名文档和私有目录，不跟随文件和目录链接', () async {
    final base = await Directory.systemTemp.createTemp('funread-import-');
    addTearDown(() => base.delete(recursive: true));
    final source = await Directory('${base.path}/books/source').create(recursive: true);
    final book = await File('${source.path}/book.txt').writeAsString('私有原件');
    await File('${source.path}/unrelated').writeAsString('不可复制');
    final destination = await Directory('${base.path}/public').create();
    const name = '《山河》作者：甲.txt';
    final saved = File('${destination.path}/$name');
    await saveSharedBook(book, name, destination.uri);
    expect(await saved.readAsString(), '私有原件');
    expect(await destination.list().length, 1);
    await saved.writeAsString('保留已有文件');
    final failed = throwsA(isA<FileSystemException>());
    await expectLater(saveSharedBook(book, name, destination.uri), failed);
    await expectLater(saveSharedBook(book, name, source.uri), failed);
    for (final bad in ['', '.', '..', '../越界.txt', '换\n行.txt', 'a\\b.txt']) {
      await expectLater(saveSharedBook(book, bad, destination.uri), failed);
    }
    final fileLink = await Link('${base.path}/book').create(book.path);
    final folderLink = await Link('${base.path}/dest').create(destination.path);
    await expectLater(saveSharedBook(File(fileLink.path), '链接.txt', destination.uri), failed);
    await expectLater(saveSharedBook(book, '链接.txt', Directory(folderLink.path).uri), failed);
    expect(await destination.list().length, 1);
    expect(await saved.readAsString(), '保留已有文件');
    expect(await book.readAsString(), '私有原件');
  });
}
