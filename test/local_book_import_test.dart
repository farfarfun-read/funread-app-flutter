import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_offline.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Library db;
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('funread-local-import-');
    db = await Library.open(root.path, 'zh_CN');
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  test('旧版导入和保存目录与 ACache 导出位置只迁移至本机，不写入通用备份', () async {
    const tree = 'content://com.android.externalstorage.documents/tree/primary%3ADownload%2FBooks';
    const xml =
        '<map><string name="importBookPath">/storage/emulated/0/图书</string>'
        '<string name="defaultBookTreeUri">$tree</string>'
        '<string name="exportBookPath">file:///storage/emulated/0/Text</string></map>';
    final local = androidPreferences(xml, local: true);
    expect(local['importBookPath'], Directory('/storage/emulated/0/图书').uri.toString());
    expect(local['defaultBookTreeUri'], tree);
    expect(local['exportBookPath'], 'file:///storage/emulated/0/Text/');
    for (final key in ['defaultBookTreeUri', 'importBookPath', 'exportBookPath']) {
      expect(androidPreferences(xml), isNot(contains(key)));
      expect(portableSettings(local), isNot(contains(key)));
      expect(androidConfig(local), isNot(contains(key)));
    }
    final file = File('${root.path}/cache/ACache/1238956674');
    expect(await legacyExportBookFolder(root), isNull);
    await file.create(recursive: true);
    await file.writeAsString('/storage/emulated/0/书籍');
    expect(await legacyExportBookFolder(root), Directory('/storage/emulated/0/书籍').uri.toString());
    await file.writeAsString(tree);
    expect(await legacyExportBookFolder(root), tree);
    for (final bad in [
      'content://provider/document/primary',
      'https://example.invalid/',
      '../path',
      'file://host/path',
    ]) {
      await file.writeAsString(bad);
      expect(await legacyExportBookFolder(root), isNull);
    }
    await file.delete();
    final other = await File('${root.path}/other').writeAsString(tree);
    await Link(file.path).create(other.path);
    expect(await legacyExportBookFolder(root), isNull);
  });

  test('导入文件名脚本只收到去掉末尾扩展名的 src，非法脚本和跨站请求回退内置规则', () async {
    const script = 'var [author, name] = src.split("-")';
    expect(await importFilenameRule('甲-星.海.txt', script), ['星.海', '甲']);
    expect(await importFilenameRule('甲-星.txt', 'name = src; author = src'), ['甲-星', '']);
    expect(await importFilenameRule('甲-星.txt', 'let name = src; const author = "甲"'), ['甲-星', '甲']);
    expect(await importFilenameRule('甲-星.txt', 'name = [src]'), isNull);
    expect(await importFilenameRule('甲-星.txt', 'name = " "; author = "甲"'), isNull);
    expect(await importFilenameRule('甲-星.txt', 'throw 1'), isNull);
    expect(await importFilenameRule('甲-星.txt', 'name=java.ajax("https://example.invalid"); author=""'), isNull);
    final options = androidPreferences(androidConfig({'bookImportFileName': script, 'localBookImportSort': 2}));
    expect(options['bookImportFileName'], script);
    expect(options['localBookImportSort'], 2);
    expect(
      portableSettings({
        'bookImportFileName': 'x\u0000',
        'localBookImportSort': 3,
        'importBookPath': 'content://private',
      }),
      isEmpty,
    );
    db.preferences(options);
    expect(db.localBookImportSort, 2);
    final url = await importPrivateBook(db, root, '甲-星.海.txt', (path) async {
      await File(path).writeAsString('春风');
    });
    final book = (await db.book(url))!;
    expect([book['name'], book['author'], book['originName']], ['星.海', '甲', '甲-星.海.txt']);
    db.preferences({'bookImportFileName': 'throw 1'});
    final next = await importPrivateBook(db, root, '《雪山》作者：乙 著.txt', (path) async {
      await File(path).writeAsString('雪山');
    });
    expect((await db.book(next))!['author'], '乙');
  });

  test('手动指定编码、分组、重名和原有书籍保护共用导入事务', () async {
    await db.saveGroup(null, '选读', 0, true, null);
    final selected = (await db.groups(all: true)).firstWhere((r) => r['groupName'] == '选读');
    final int id = selected['groupId'];
    Future<void> save(String path) async {
      await File(path).writeAsBytes([0xd6, 0xd0, 0xce, 0xc4]);
    }

    await expectLater(importPrivateBook(db, root, '甲.txt', save, charset: 'UTF-8'), throwsFormatException);
    await expectLater(
      importPrivateBook(db, root, '甲.txt', save, charset: 'GBK', groups: {id: '过期'}),
      throwsFormatException,
    );
    expect((await db.books()), isEmpty);
    final url = await importPrivateBook(db, root, '甲.txt', save, charset: 'GBK', groups: {id: '选读'});
    final book = (await db.book(url))!;
    expect(book['charset'], 'GBK');
    expect(book['group'], id);
    final row = (await db.directory(url)).single;
    expect(await db.localChapter(row), '中文');
    await db.bookmark(row, 1, '文', '保留');
    await expectLater(importPrivateBook(db, root, '《甲》.txt', save, charset: 'GBK'), throwsFormatException);
    expect((await db.marks(book)).single['content'], '保留');
    expect((await db.books()).single['bookUrl'], url);
    expect(await Directory('${root.path}/books').list().length, 1);
  });
}
