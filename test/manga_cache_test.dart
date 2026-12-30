import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/manga_cache.dart';

final class _RealHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('漫画保留数量与旧版备份互通，接受 0 至 999', () {
    for (final count in [0, 4, 999]) {
      final prefs = androidPreferences(androidConfig({'imageRetainNum': count}));
      expect(prefs['imageRetainNum'], count);
      expect(portableSettings(prefs)['imageRetainNum'], count);
    }
    for (final invalid in [-1, 1000, true, '8']) {
      expect(portableSettings({'imageRetainNum': invalid}), isEmpty);
    }
  });

  test('漫画自动缓存按章节进度保留双侧边界，0 不清理，显式清理保护本地原件和手动下载', () async {
    final sandbox = await Directory.systemTemp.createTemp('manga-cache-');
    addTearDown(() => sandbox.delete(recursive: true));
    final data = await Directory('${sandbox.path}/data').create();
    final alias = await Link('${sandbox.path}/user-0').create(data.path);
    final root = await Directory('${alias.path}/databases').create();
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final origin = 'http://127.0.0.1:${server.port}';
    final requests = <String>[];
    final image = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    server.listen((event) async {
      requests.add(event.uri.path);
      event.response.headers.contentType = ContentType('image', 'png');
      event.response.add([...image, requests.length]);
      await event.response.close();
    });
    await db.importSources(false, false, [
      {'bookSourceUrl': origin, 'bookSourceName': '本地漫画测试', 'bookSourceType': 2},
    ]);
    final source = await db.source(false, origin);
    const url = '漫画示例';
    await db.onlineBook({'origin': origin, 'bookUrl': url, 'tocUrl': 'toc', 'name': url, 'author': '甲'}, [
      for (var i = 0; i < 6; i++)
        {'title': '第$i话', 'url': 'chapter$i', 'volume': false, 'vip': false, 'pay': false},
    ], source['lastUpdateTime']);
    final chapters = await db.directory(url);
    await db.progress((await db.book(url))!, chapters[2], 0, DateTime.now().millisecondsSinceEpoch);
    const id = '00000000-1111-2222-3333-444444444444';
    final manual = await File('${root.path}/media/$id/0').create(recursive: true);
    await manual.writeAsString('手动下载');
    await db.cacheMedia(source, chapters[0], jsonEncode([id, 1, false]));
    final local = await importPrivateBook(db, root, '原件.txt', (path) async {
      await File(path).writeAsString('本地书籍');
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      Future<List<int>> page(int i, {bool refresh = false, Map? from}) => mangaImage(
        db, url, chapters[i]['url'], '$origin/$i?sig=hidden', from ?? source, refresh: refresh);
      Future<void> allPages() async {
        for (var i = 0; i < chapters.length; i++) {
          await page(i);
        }
      }
      await allPages();
      expect(requests, ['/0', '/1', '/2', '/3', '/4', '/5']);
      await cleanMangaCache(db);
      await allPages();
      expect(requests.length, 6);
      await cleanMangaCache(db, retain: 1, ahead: 2);
      await allPages();
      expect(requests.skip(6), ['/0', '/5']);
      final original = await page(2);
      final renewed = await page(2, refresh: true);
      expect(original, isNot(renewed));
      expect(await page(2), renewed);
      expect(await page(2, from: {...source, 'lastUpdateTime': -1}), isNot(renewed));
      expect(requests.length, 10);
      final cache = Directory('${root.path}/manga-cache');
      final folder = (await cache.list().single) as Directory;
      expect(await folder.list().length, 7);
      final files = await folder.list().toList();
      expect(files.any((item) => item.path.contains('hidden')), false);
      final other = await File('${folder.path}/readme.txt').writeAsString('保留');
      final link = await Link('${folder.path}/${'0' * 64}-${'1' * 64}.img').create(manual.path);
      await cleanMangaCache(db, all: true);
      expect(await folder.list().length, 2);
      expect(await other.readAsString(), '保留');
      expect(await link.exists(), true);
      expect(await File(local).readAsString(), '本地书籍');
      expect(await (await savedMedia(db, url))[0]!.file(0).readAsString(), '手动下载');
      await expectLater(mangaImage(db, url, 'c', '$origin/cancel', source, cancel: (cancel) => cancel()),
          throwsA(isA<HttpException>()));
      expect(requests.length, 10);

      final moved = await cache.rename('${root.path}/isolated');
      await Link(cache.path).create(moved.path);
      await page(1);
      await page(1);
      expect(requests.skip(10), ['/1', '/1']);
      expect(await folder.list().length, 2);
      await cleanMangaCache(db, all: true);
      expect(await folder.list().length, 2);
    }, _RealHttp());
  });
}
