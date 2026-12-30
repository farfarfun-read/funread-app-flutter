import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/source_reader.dart';

final class _RealHttp extends HttpOverrides {}

void main() {
  test('来源输入接受三种应用协议，保留编码后的来源参数且拒绝其他操作', () {
    const target = 'https://example.test/a?q=1%2B2&b=3#requestWithoutUA';
    for (final scheme in ['funread', 'legado', 'yuedu']) {
      for (final kind in ['bookSource', 'rssSource']) {
        final link = Uri(scheme: scheme, host: 'import', path: '/$kind', queryParameters: {'src': target});
        final address = Uri.parse(sourceImportAddress(link.toString())!);
        expect(address.scheme, 'funread');
        expect(importRoute(address), kind);
        expect(importTarget(address), target);
      }
    }
    for (final link in [
      'legado://import/readConfig?src=https://example.test',
      'https://import/bookSource?src=https://example.test',
      'yuedu://import/bookSource?src=file:///a',
      'legado://import/bookSource?src=content://other/a',
      'funread://import/bookSource?src=https://a&src=https://b',
      'legado://import:80/bookSource?src=https://example.test',
      'yuedu://other/rssSource?src=https://example.test',
    ]) {
      expect(sourceImportAddress(link), isNull, reason: link);
    }
    expect(sharedConfig('{"sourceUrls":["https://example.test/a"]}'), isTrue);
    expect(sharedConfig('{"sourceUrls":[]}'), isFalse);
  });

  final requests = <(String, String?)>[];
  late String base;
  Future<void> connect(Future<void> Function() run) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    base = 'http://127.0.0.1:${server.port}';
    requests.clear();
    server.listen((event) async {
      requests.add((event.uri.path, event.headers.value(HttpHeaders.userAgentHeader)));
      expect(event.method, 'GET');
      expect(event.headers.value('cookie'), isNull);
      expect(event.headers.value('authorization'), isNull);
      final response = event.response;
      response.headers.contentType = ContentType.json;
      switch (event.uri.path) {
        case '/one':
          response.write('[{"bookSourceUrl":"a","bookSourceName":"甲"}]');
        case '/two':
          response.add(await sharedJsonArchive(utf8.encode('[{"bookSourceUrl":"b","bookSourceName":"乙"}]'),
              name: 'sources.json'));
        case '/rss':
          response.write('[{"sourceUrl":"c","sourceName":"丙"}]');
        case '/nested':
          response.write(jsonEncode({'sourceUrls': ['$base/one']}));
        case '/rule':
          response.write('[{"name":"规则","pattern":"a"}]');
        case '/redirect':
          response.statusCode = 302;
          response.headers.set(HttpHeaders.locationHeader, '/one');
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
    await HttpOverrides.runWithHttpOverrides(run, _RealHttp());
  }

  test('预先验证多地址，再一次确认，取消、非法地址和不匹配的导入入口均不联网', () => connect(() async {
    var confirmations = 0;
    Future<bool> cancel(List<String> urls) async {
      confirmations++;
      expect(urls, ['$base/one', '$base/two']);
      return false;
    }
    expect(await downloadSourceList(['$base/one', '$base/two'], confirm: cancel), isNull);
    for (final value in ['file:///a', 'content://other/secret', 'https://u:p@example.test', 'invalid', null, 1]) {
      await expectLater(downloadSourceList(['$base/one', value], confirm: cancel), throwsFormatException);
    }
    await expectLater(downloadSourceList([], confirm: cancel), throwsFormatException);
    await expectLater(downloadSourceList(['$base/one'], expected: 'replaceRule', confirm: cancel), throwsFormatException);
    expect(confirmations, 1);
    expect(requests, isEmpty);
  }));

  test('书源和订阅源按给定顺序合并 JSON 与 ZIP，请求标记仅影响单次导入和对应重定向', () => connect(() async {
    final urls = ['$base/two', '$base/redirect#requestWithoutUA'];
    final rows = await downloadSourceList(urls, expected: 'bookSource', confirm: (addresses) async {
      expect(addresses, urls);
      return true;
    });
    expect(rows!.map((row) => row['bookSourceName']), ['乙', '甲']);
    final rss = await downloadSourceList(['$base/rss'], expected: 'sources', confirm: (_) async => true);
    expect(rss!.single['sourceName'], '丙');
    expect(utf8.decode(await sourceConfigBytes('$base/one#requestWithoutUA')), contains('甲'));
    await sourceDocument('$base/one#requestWithoutUA');
    expect(requests, [
      ('/two', sourceUserAgent), ('/redirect', null), ('/one', null), ('/rss', sourceUserAgent),
      ('/one', null), ('/one', sourceUserAgent),
    ]);
  }));

  test('多地址中途失败时不返回部分来源，不递归下载、不混入其他来源或规则', () => connect(() async {
    for (final path in ['/rss', '/nested', '/rule', '/error']) {
      requests.clear();
      await expectLater(downloadSourceList(['$base/one', '$base$path', '$base/two'], confirm: (_) async => true),
          path == '/error' ? throwsA(isA<HttpException>()) : throwsFormatException);
      expect(requests.map((request) => request.$1), ['/one', path]);
    }
    await expectLater(downloadSourceList(['$base/rss'], expected: 'bookSource', confirm: (_) async => true),
        throwsFormatException);
  }));
}
