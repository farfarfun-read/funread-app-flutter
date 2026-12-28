import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';

class _TestTrust extends HttpOverrides {
  _TestTrust(this.cert);
  final String cert;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(SecurityContext()..setTrustedCertificates(cert));
}

void main() {
  test('HTTPS WebDAV preserves concurrent progress and only writes with a strong ETag', () async {
    final dir = await Directory.systemTemp.createTemp('funread-dav-');
    addTearDown(() => dir.delete(recursive: true));
    final cert = '${dir.path}/cert.pem', key = '${dir.path}/key.pem';
    final result = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=IP:127.0.0.1', '-keyout', key, '-out', cert,
    ]);
    expect(result.exitCode, 0, reason: result.stderr);
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0,
        SecurityContext()..useCertificateChain(cert)..usePrivateKey(key));
    addTearDown(() => server.close(force: true));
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
    var uploaded = false;
    server.listen((request) async {
      final response = request.response;
      final body = await utf8.decoder.bind(request).join();
      expect(request.headers.value('authorization'), 'Basic ${base64Encode(utf8.encode('ci:secret'))}');
      if (request.uri.path.startsWith('/dav/books/')) {
        if (request.method == 'PUT') {
          expect(request.uri.pathSegments.last, '水 月.txt');
          expect(request.headers.value('if-none-match'), '*');
          expect(body, '水月');
          response.statusCode = uploaded ? 412 : 201;
          uploaded = true;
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
    expect(uploaded, true);
    await expectLater(dav.uploadBook(XFile(export.path)), throwsFormatException);
    await expectLater(dav.uploadBook(XFile(cert)), throwsFormatException);
    Future<void> sync() => dav.sync(db, (_, _) {});
    await sync();
    expect(writes, ['*']);
    final first = remote!;
    remote = jsonEncode({...jsonDecode(first) as Map, 'durChapterIndex': 1, 'durChapterTitle': '第二章'});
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
  });
}
