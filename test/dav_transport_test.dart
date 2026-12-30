import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/local_backups.dart';

class _TestTrust extends HttpOverrides {
  _TestTrust(this.cert);
  final String cert;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(SecurityContext()..setTrustedCertificates(cert));
}

Future<(HttpServer, String)> _localDav(Directory dir) async {
  final cert = '${dir.path}/cert.pem', key = '${dir.path}/key.pem';
  final result = await Process.run('openssl', [
    'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=IP:127.0.0.1', '-keyout', key, '-out', cert,
  ]);
  expect(result.exitCode, 0, reason: result.stderr);
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0,
      SecurityContext()..useCertificateChain(cert)..usePrivateKey(key));
  addTearDown(() => server.close(force: true));
  return (server, cert);
}

void main() {
  test('切换后台等待读取进度落盘，远端领先、页面失效或账号撤销时不上传', () async {
    const key = 'funread.webdav';
    final dir = await Directory.systemTemp.createTemp('funread-dav-pause-');
    addTearDown(() => dir.delete(recursive: true));
    final (server, cert) = await _localDav(dir);
    final db = await Library.open(dir.path, 'zh_CN');
    addTearDown(db.close);
    final file = await File('${dir.path}/books/one/book.txt').create(recursive: true);
    await file.writeAsString('第一章\n风起。\n第二章\n雨落。');
    await db.importLocal(file.path, '山雨.txt');
    final book = (await db.books()).single;
    final String url = book['bookUrl'];
    final toc = await db.directory(url);
    final methods = <String>[];
    final account = ['https://127.0.0.1:${server.port}/', 'reader', 'secret'];
    void optIn(bool enabled) => FlutterSecureStorage.setMockInitialValues({key: jsonEncode([...account, enabled])});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    String? remote;
    var revoke = false;
    server.listen((request) async {
      methods.add(request.method);
      final response = request.response;
      final body = await utf8.decoder.bind(request).join();
      switch (request.method) {
        case 'GET':
          if (revoke) optIn(false);
          if (remote == null) {
            response.statusCode = 404;
          } else {
            response.headers.set('etag', '"edition"');
            response.add(utf8.encode(remote!));
          }
        case 'MKCOL':
          response.statusCode = 201;
        case 'PUT':
          if (remote == null) {
            expect(request.headers.value('if-none-match'), '*');
          } else {
            expect(request.headers.value('if-match'), '"edition"');
          }
          remote = body;
          response.statusCode = 201;
        default:
          fail(request.method);
      }
      await response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      Future<void> pause({bool current = true, Future<void>? writes}) =>
          pauseReadingProgress(db, url, writes ?? Future.value(), () => current);
      optIn(false);
      await pause();
      optIn(true);
      await pause(current: false);
      expect(methods, isEmpty);
      final writes = Completer<void>();
      final pending = pause(writes: writes.future);
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.progress(book, toc.last, 1, now);
      expect(methods, isEmpty);
      writes.complete();
      await pending;
      expect(methods, ['GET', 'MKCOL', 'PUT']);
      final saved = jsonDecode(remote!) as Map;
      expect([saved['durChapterIndex'], saved['durChapterPos']], [1, 1]);
      await db.progress((await db.book(url))!, toc.first, 0, now + 1);
      remote = jsonEncode({...saved, 'durChapterTime': now + 2});
      methods.clear();
      await pause();
      expect(methods, ['GET']);
      expect((await db.book(url))!['durChapterIndex'], 0);
      await expectLater(syncSavedBook(db, url, opening: true, confirm: (_, _) async {
        remote = jsonEncode({...saved, 'durChapterPos': 2, 'durChapterTime': now + 3});
        return true;
      }), throwsFormatException);
      expect((await db.book(url))!['durChapterIndex'], 0);
      expect(methods, ['GET', 'GET', 'GET']);
      // The remote device runs a minute ahead. The accepted position must not
      // block the very next page save, or let a pre-sync reader overwrite it.
      final old = (await db.book(url))!;
      final ahead = now + 60000;
      remote = jsonEncode({...saved, 'durChapterTime': ahead});
      await syncSavedBook(db, url, opening: true, confirm: (_, _) async => true);
      final opened = (await db.reader('text', url))['book'] as Map;
      expect(opened['durChapterTime'], ahead);
      expect(opened['durChapterPos'], 1);
      await expectLater(db.progress(old, toc.first, 0, readerProgressTime(old)), throwsFormatException);
      await expectLater(db.progress(opened, toc.first, 0, now), throwsFormatException);
      await db.progress(opened, toc.last, 2, readerProgressTime(opened));
      expect((await db.reader('text', url))['position'], 2);
      methods.clear();
      await pause();
      expect(methods, ['GET', 'PUT']);
      expect(jsonDecode(remote!)['durChapterPos'], 2);
      expect(jsonDecode(remote!)['durChapterTime'], greaterThanOrEqualTo(ahead));
      methods.clear();
      remote = null;
      revoke = true;
      await pause();
      expect(methods, ['GET']);
      expect(remote, isNull);
      FlutterSecureStorage.setMockInitialValues({key: '["secret",'});
      await expectLater(syncSavedBook(db, url, opening: true),
          throwsA(isA<FormatException>().having((e) => e.toString(), 'error', isNot(contains('secret')))));
    }, _TestTrust(cert));
  });

  test('HTTPS WebDAV preserves concurrent progress and only writes with a strong ETag', () async {
    final dir = await Directory.systemTemp.createTemp('funread-dav-');
    addTearDown(() => dir.delete(recursive: true));
    final (server, cert) = await _localDav(dir);
    final db = await Library.open(dir.path, 'zh_CN');
    addTearDown(db.close);
    final file = await File('${dir.path}/books/one/book.txt').create(recursive: true);
    await file.writeAsString('第一章\n水\n第二章\n月');
    await db.importLocal(file.path, '水月.txt');
    final book = (await db.books()).single;
    final path = Uri.parse('/dav/bookProgress/${progressFile(book)}').path;
    String? remote;
    var tag = '"first"', conflict = false;
    final writes = <String?>[];
    final uploaded = <String, String>{};
    server.listen((request) async {
      final response = request.response;
      final body = await utf8.decoder.bind(request).join();
      expect(request.headers.value('authorization'), 'Basic ${base64Encode(utf8.encode('ci:secret'))}');
      if (request.uri.path.startsWith('/dav/books/')) {
        if (request.method == 'PUT') {
          final name = request.uri.pathSegments.last;
          expect(request.headers.value('if-none-match'), '*');
          response.statusCode = uploaded.containsKey(name) ? 412 : 201;
          uploaded.putIfAbsent(name, () => body);
        } else {
          expect(request.method, 'MKCOL');
          response.statusCode = 405;
        }
        await response.close();
        return;
      }
      expect(request.uri.path, request.method == 'MKCOL' ? '/dav/bookProgress/' : path);
      switch (request.method) {
        case 'MKCOL':
          response.statusCode = 405;
        case 'GET':
          if (remote == null) {
            response.statusCode = 404;
          } else {
            response.headers.set('etag', tag);
            response.add(utf8.encode(remote!));
          }
        case 'PUT':
          writes.add(request.headers.value(remote == null ? 'if-none-match' : 'if-match'));
          if (conflict) {
            response.statusCode = 412;
          } else {
            remote = body;
          }
        default:
          fail('Unexpected method ${request.method}');
      }
      await response.close();
    });
    final dav = HttpOverrides.runWithHttpOverrides(
        () => Dav('https://127.0.0.1:${server.port}/dav/', 'ci', 'secret'), _TestTrust(cert));
    addTearDown(dav.close);
    final export = await File('${dir.path}/水 月.txt').writeAsString('水月');
    await dav.uploadBook(XFile(export.path));
    expect(uploaded, {'水 月.txt': '水月'});
    await export.writeAsString('不可覆盖已有导出');
    await expectLater(dav.uploadBook(XFile(export.path)), throwsFormatException);
    expect(uploaded, {'水 月.txt': '水月'});
    await expectLater(dav.uploadBook(XFile(cert)), throwsFormatException);
    for (final name in ['../水月.txt', '水月%2f一.txt', '水月.epub', '水月']) {
      await expectLater(dav.uploadBook(XFile(file.path), name: name), throwsFormatException);
    }
    expect(await dav.uploadLocalBook(db, book, (_, _) async => false), isFalse);
    expect(uploaded.length, 1);
    Future<bool> confirm(String name, Uri folder) async {
      expect(name, '水月.txt');
      expect(folder, dav.root.resolve('books/'));
      return true;
    }
    await expectLater(dav.uploadLocalBook(db, {...book, 'name': '另一册'}, confirm), throwsFormatException);
    expect(await dav.uploadLocalBook(db, book, confirm), isTrue);
    expect(uploaded['水月.txt'], await file.readAsString());
    await expectLater(dav.uploadLocalBook(db, book, confirm), throwsFormatException);
    final pdf = await File('${dir.path}/book.pdf').writeAsString('PDF');
    await dav.uploadBook(XFile(pdf.path), name: '水月.PDF');
    expect(uploaded['水月.PDF'], 'PDF');
    expect(uploaded.length, 3);
    Future<void> sync() => dav.sync(db, (_, _) {});
    await sync();
    expect(writes, ['*']);
    final first = remote!;
    remote = jsonEncode({...jsonDecode(first) as Map, 'durChapterIndex': 1, 'durChapterTitle': '第二章'});
    await db.bookSimulation((await db.books()).single, 0, 1, true, DateTime.now());
    await dav.sync(db, (_, _) {}, downloadOnly: true, confirm: (_, _) async {
      fail('模拟追读尚未解锁的章节不能提示同步');
    });
    expect((await db.books()).single['durChapterIndex'], 0);
    await db.bookSimulation((await db.books()).single, 0, 1, false, DateTime.now());
    await dav.sync(db, (_, _) {}, downloadOnly: true, confirm: (title, offset) async {
      expect([title, offset], ['第二章', 0]);
      return false;
    });
    expect((await db.books()).single['durChapterIndex'], 0);
    expect(writes, ['*']);
    await dav.sync(db, (_, _) {}, downloadOnly: true, confirm: (_, _) async => true);
    expect((await db.books()).single['durChapterIndex'], 1);
    remote = first;
    for (final invalid in ['*', 'W/"first"', '"one","two"']) {
      tag = invalid;
      await expectLater(sync(), throwsFormatException);
    }
    expect(writes, ['*']);
    tag = '"second"';
    conflict = true;
    await expectLater(sync(), throwsFormatException);
    expect(remote, first);
    conflict = false;
    await sync();
    expect(writes, ['*', '"second"', '"second"']);
    expect(jsonDecode(remote!)['durChapterIndex'], 1);

    // Reader commands never fall through to the opposite direction.
    final latest = remote;
    final String url = book['bookUrl'];
    Future<String?> transfer(ProgressDirection direction, Future<bool> Function(String, int) confirm) =>
        dav.readerProgress(db, url, direction, current: () async => true, confirm: confirm);
    Future<bool> never(String _, int _) async => fail('不应要求确认');
    Future<bool> accept(String _, int _) async => true;
    Future<bool> cancel(String _, int _) async => false;
    const pull = ProgressDirection.pull, overwrite = ProgressDirection.overwrite;
    remote = null;
    expect(await transfer(pull, never), 'missing');
    remote = first;
    expect(await transfer(pull, (title, pos) async {
      expect([title, pos], ['第一章', 0]);
      return false;
    }), isNull);
    await expectLater(transfer(pull, (_, _) async {
      tag = '"changed"';
      return true;
    }), throwsFormatException);
    expect((await db.book(url))!['durChapterIndex'], 1);
    expect(await transfer(pull, accept), 'download');
    expect((await db.book(url))!['durChapterIndex'], 0);
    expect(await transfer(pull, never), 'equal');
    expect(writes.length, 3);
    remote = latest;
    const tap = ProgressDirection.sync;
    expect(await transfer(tap, (title, position) async {
      expect([title, position], ['第二章', 0]);
      return false;
    }), isNull);
    expect((await db.book(url))!['durChapterIndex'], 0);
    await expectLater(transfer(tap, (_, _) async {
      tag = '"changed-again"';
      return true;
    }), throwsFormatException);
    expect((await db.book(url))!['durChapterIndex'], 0);
    expect(await transfer(tap, accept), 'download');
    expect(await transfer(tap, never), 'equal');
    expect(writes.length, 3);
    remote = first;
    expect(await transfer(pull, accept), 'download');
    remote = latest;
    expect(await transfer(overwrite, cancel), isNull);
    tag = 'W/"stale"';
    await expectLater(transfer(overwrite, never), throwsFormatException);
    tag = '"current"';
    await expectLater(transfer(overwrite, (_, _) async {
      await db.progress((await db.book(url))!, (await db.directory(url)).first, 1,
          DateTime.now().millisecondsSinceEpoch);
      return true;
    }), throwsFormatException);
    expect(writes.length, 3);
    conflict = true;
    await expectLater(transfer(overwrite, accept), throwsFormatException);
    expect(remote, latest);
    conflict = false;
    expect(await transfer(overwrite, accept), 'upload');
    expect(jsonDecode(remote!)['durChapterIndex'], 0);
    expect(jsonDecode(remote!)['durChapterPos'], 1);
    expect(writes.last, '"current"');
    remote = null;
    expect(await transfer(overwrite, accept), 'upload');
    expect(writes.last, '*');
    remote = jsonEncode({...jsonDecode(latest!) as Map, 'durChapterTime': DateTime.now().millisecondsSinceEpoch});
    await db.bookSimulation((await db.books()).single, 0, 1, true, DateTime.now());
    expect(await transfer(pull, never), 'hidden');
    expect(await transfer(tap, never), 'hidden');
    await db.bookSimulation((await db.books()).single, 0, 1, false, DateTime.now());
    expect(await transfer(pull, never), 'download');
    expect((await db.book(url))!['durChapterIndex'], 1);
    expect(writes.length, 6);

    FlutterSecureStorage.setMockInitialValues({
      'funread.webdav': jsonEncode([dav.root.toString(), 'ci', 'secret', true]),
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    Future<String?> saved(Future<bool> Function(String, int) confirm) => HttpOverrides.runWithHttpOverrides(
      () => Dav.savedReaderProgress(db, url, overwrite, current: () => true, confirm: confirm), _TestTrust(cert),
    );
    expect(await saved(cancel), isNull);
    await expectLater(saved((_, _) async {
      await const FlutterSecureStorage().delete(key: 'funread.webdav');
      return true;
    }), throwsFormatException);
    expect(writes.length, 6);
    FlutterSecureStorage.setMockInitialValues({'funread.webdav': '["reader", "secret"'});
    expect(await Dav.hasReaderAccount(), isFalse);
    await expectLater(saved(never), throwsA(isA<FormatException>().having(
      (e) => e.toString(), 'error', isNot(contains('secret')),
    )));
    remote = first;
    expect(await transfer(tap, never), 'upload');
    expect(jsonDecode(remote!)['durChapterIndex'], 1);
    expect(writes.last, '"current"');
    remote = null;
    expect(await transfer(tap, never), 'upload');
    expect(writes.last, '*');
  });

  test('书库和启动恢复限定 HTTPS 目录，使用强 ETag 并拒绝过期备份', () async {
    final root = await Directory.systemTemp.createTemp('funread-dav-library-');
    addTearDown(() => root.delete(recursive: true));
    final (server, cert) = await _localDav(root);
    final origin = 'https://127.0.0.1:${server.port}';
    final requests = <String>[];
    var conflict = false;
    server.listen((request) async {
      await request.drain<void>();
      final path = Uri.decodeComponent(request.uri.path);
      final response = request.response;
      requests.add('${request.method} $path');
      expect(request.headers.value('authorization'), 'Basic ${base64Encode(utf8.encode('ci:secret'))}');
      if (request.method == 'PROPFIND') {
        expect(request.headers.value('Depth'), '1');
        final entries = switch (path) {
          '/dav/funread/books/' => '''
            <response><href>/dav/funread/books/</href></response>
            <response><href>/dav/funread/books/子目录/</href><resourcetype><collection/></resourcetype></response>
            <response><href>/dav/funread/books/book%20A.txt</href><getetag>"txt"</getetag>
              <getlastmodified>Thu, 01 Jan 1970 00:03:00 GMT</getlastmodified></response>
            <response><href>/dav/funread/books/雪.ZIP</href><getetag>W/"weak"</getetag></response>
            <response><href>/dav/funread/books/a.7z</href><getlastmodified>invalid</getlastmodified></response>
            <response><href>/dav/funread/books/.hidden</href></response>
            <response><href>/dav/funread/books/sub/越界.epub</href></response>
            <response><href>/dav/funread/books/a%2fb.txt</href></response>
            <response><href>/dav/funread/books/file.pdf%252Fbook.epub</href></response>
            <response><href>https://remote.invalid/dav/funread/books/book.txt</href></response>''',
          '/dav/funread/books/子目录/' => '''
            <response><href>/dav/funread/books/子目录/第1本.RAR</href></response>''',
          '/dav/funread/' => '''
            <response><href>/dav/funread/backup.zip</href><getetag>"backup"</getetag>
              <getlastmodified>Thu, 01 Jan 1970 00:04:00 GMT</getlastmodified></response>''',
          _ => fail('不应读取 $path'),
        };
        response.statusCode = 207;
        response.add(utf8.encode('<multistatus xmlns="DAV:">$entries</multistatus>'));
      } else {
        expect(request.method, 'GET');
        final backup = path == '/dav/funread/backup.zip';
        if (!backup) expect(path, '/dav/funread/books/book A.txt');
        expect(request.headers.value('if-match'), backup ? '"backup"' : '"txt"');
        response.statusCode = conflict ? 412 : 200;
        if (!conflict) response.add(utf8.encode(backup ? '备份' : '书'));
      }
      await response.close();
    });
    final dav = HttpOverrides.runWithHttpOverrides(
        () => Dav('$origin/dav/', 'ci', 'secret', folder: 'funread'), _TestTrust(cert));
    addTearDown(dav.close);
    final target = File('${root.path}/file');
    final result = await dav.remoteBooks(['books']);
    // The book list sorts after filtering. Preserve the server's order until then.
    expect(result.map((row) => row.name), ['子目录', 'book A.txt', '雪.ZIP', 'a.7z']);
    final txt = result[1];
    expect(result.first.folder, isTrue);
    expect(result[2].revision, isNull);
    expect(result[2].archive, isTrue);
    expect(result.last.revision, isNull);
    expect(result.last.archive, isTrue);
    expect(result[2].modified, 0);
    expect(result.last.modified, 0);
    expect(txt.modified, 180000);
    expect(dav.children('''<multistatus xmlns="DAV:">
      <response><href>/dav/funread/books/雪.ZIP</href></response>
      <response><href>/dav/funread/books/子目录/</href><resourcetype><collection/></resourcetype></response>
      <response><href>/dav/funread/books/a.7z</href></response>
      </multistatus>''', ['books']).map((row) => row['name']), ['子目录', 'a.7z', '雪.ZIP']);
    expect((await dav.remoteBooks(['books', '子目录'])).single.archive, isTrue);
    await expectLater(dav.remoteBooks(['books', '..']), throwsFormatException);
    await expectLater(dav.downloadBook(['books'], result.first, target), throwsFormatException);
    await expectLater(dav.downloadBook(['books'], const RemoteFile('folder/book.txt'), target), throwsFormatException);
    await expectLater(dav.downloadBook(['books'], const RemoteFile('large.pdf', size: 9 << 30), target), throwsFormatException);
    expect(requests, ['PROPFIND /dav/funread/books/', 'PROPFIND /dav/funread/books/子目录/']);
    await dav.downloadBook(['books'], txt, target);
    expect(await target.readAsString(), '书');
    conflict = true;
    await expectLater(dav.downloadBook(['books'], txt, target), throwsFormatException);
    expect(await target.readAsString(), '书');
    conflict = false;
    requests.clear();
    BackupCandidate candidate({String name = 'backup.zip', String tag = 'backup', int minute = 4}) =>
        dav.backupCandidate('<multistatus xmlns="DAV:"><response><href>/dav/funread/$name</href>'
            '<getetag>"$tag"</getetag><getlastmodified>Thu, 01 Jan 1970 00:0$minute:00 GMT</getlastmodified>'
            '</response></multistatus>', 0)!;
    for (final other in [Dav('$origin/dav/', 'other', 'pass', folder: 'funread'), Dav('$origin/dav/', 'ci', 'secret')]) {
      await expectLater(other.downloadCheckedBackup(candidate(), target), throwsFormatException);
      other.close();
    }
    expect(requests, isEmpty);
    await expectLater(dav.downloadCheckedBackup(candidate(minute: 3), target), throwsFormatException);
    await expectLater(dav.downloadCheckedBackup(candidate(name: 'FunRead-123.zip'), target), throwsFormatException);
    await expectLater(dav.downloadCheckedBackup(candidate(tag: 'old'), target), throwsFormatException);
    expect(requests.where((r) => r.startsWith('GET')), isEmpty);
    await dav.downloadCheckedBackup(candidate(), target);
    expect(await target.readAsString(), '备份');
    expect(requests.last, 'GET /dav/funread/backup.zip');
  });

  test('每日自动备份保留手动 ZIP，授权只对保存的账号生效，同名远程副本不覆盖', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final root = await Directory.systemTemp.createTemp('funread-daily-');
    addTearDown(() => root.delete(recursive: true));
    const provider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(provider, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(provider, null));
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final (server, cert) = await _localDav(root);
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final file = await File('${root.path}/books/one/book.txt').create(recursive: true);
    await file.writeAsString('第一章\n水\n第二章\n月');
    final url = await db.importLocal(file.path, '春天.txt');
    await db.progress((await db.book(url))!, (await db.directory(url)).last, 1, DateTime.now().millisecondsSinceEpoch);
    final manual = await File('${(await backupDirectory()).path}/backup.zip').writeAsString('手动备份');
    final account = ['https://127.0.0.1:${server.port}/dav/', 'ci', 'secret', true, 'funread', '甲/乙', true, true];
    void authorize(bool allow) => FlutterSecureStorage.setMockInitialValues({
      'funread.webdav': jsonEncode([...account, if (allow) true]),
    });
    final requests = <String>[];
    final uploaded = <int>[];
    var exists = false, revoke = false;
    const name = 'backup2026-12-30-甲_乙.zip';
    server.listen((request) async {
      requests.add('${request.method} ${Uri.decodeComponent(request.uri.path)}');
      final response = request.response;
      if (request.method == 'PROPFIND') {
        await request.drain<void>();
        if (revoke) authorize(false);
        final row = exists ? '<response><href>/dav/funread/$name</href></response>' : '';
        response.statusCode = 207;
        response.add(utf8.encode('<multistatus xmlns="DAV:">$row</multistatus>'));
      } else {
        expect(request.method, 'PUT');
        expect(request.headers.value('if-none-match'), '*');
        await request.forEach(uploaded.addAll);
        response.statusCode = 201;
      }
      await response.close();
    });
    final at = DateTime(2026, 12, 30, 16);
    final now = at.millisecondsSinceEpoch;
    Future<int?> run([Map options = const {}]) => HttpOverrides.runWithHttpOverrides(
      () => automaticBackup(db, options, at), _TestTrust(cert),
    );
    authorize(false);
    expect(await run({'lastBackup': now - Duration.millisecondsPerDay}), isNull);
    expect((await localBackupFiles()).length, 1);
    expect(await run({'lastBackup': now - Duration.millisecondsPerDay - 1}), now);
    expect(requests, isEmpty);
    final automatic = (await localBackupFiles()).singleWhere((f) => f.path != manual.path);
    expect(automatic.path, endsWith('/automatic/backup.zip'));
    authorize(true);
    final dir = await Directory('${root.path}/chosen').create();
    await setBackupFolder(dir.uri);
    expect(await run({'onlyLatestBackup': false}), now);
    expect(requests, ['PROPFIND /dav/funread/', 'PUT /dav/funread/$name']);
    final history = (await localBackupFiles()).singleWhere((f) => f.path.endsWith(name));
    expect(uploaded, await history.readAsBytes());
    expect(await File('${dir.path}/$name').readAsBytes(), uploaded);
    final copy = await File('${root.path}/backups/check/copy.zip').create(recursive: true);
    await copy.writeAsBytes(uploaded);
    expect(await db.backupAccounts(copy.path, 'unused'), isEmpty);
    final target = await Directory('${root.path}/reader').create();
    final other = await Library.open(target.path, 'zh_CN');
    addTearDown(other.close);
    final restored = await File('${target.path}/backups/check/copy.zip').create(recursive: true);
    await copy.copy(restored.path);
    final result = await other.restore(restored.path);
    expect(result['settings'], isNotEmpty);
    expect(result['androidLocalPending'], 1);
    final pending = (await other.books()).single;
    expect(pending['bookUrl'], startsWith('pending-local:'));
    expect(pending['originName'], '春天.txt');
    expect(pending['durChapterIndex'], 1);
    expect(pending['durChapterPos'], 1);
    expect(jsonEncode(pending), isNot(contains(root.path)));
    expect(await manual.readAsString(), '手动备份');
    await automatic.delete();
    requests.clear();
    exists = true;
    expect(await run(), now);
    expect(await automatic.exists(), isFalse);
    expect(requests, ['PROPFIND /dav/funread/']);
    requests.clear();
    exists = false;
    revoke = true;
    expect(await run(), now);
    expect(await automatic.exists(), isTrue);
    expect(requests, ['PROPFIND /dav/funread/']);
    expect(await manual.readAsString(), '手动备份');
  });
}
