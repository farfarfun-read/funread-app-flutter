import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/source_fields.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:funread_app_flutter/source_session.dart';

final class _RealHttp extends HttpOverrides {}

final class _SourceAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    expect(key, 'android/app/src/main/assets/18PlusList.txt');
    final line = base64Encode(utf8.encode('restricted.test'));
    return ByteData.sublistView(utf8.encode('$line\r\n\n$line\n'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const legacy = {
    'bookSourceName': '旧音频', 'bookSourceUrl': 'https://old.invalid', 'bookSourceType': 'AUDIO',
    'serialNumber': 7, 'enable': false, 'httpUserAgent': '测试 UA', 'bookSourceGroup': '甲',
    'ruleBookUrlPattern': '/books/.*', 'ruleSearchUrl': '/find@q=searchKey&p={searchPage+1}|charset=gbk@Header:{"X":"A"}',
    'ruleFindUrl': '推荐::/a?p=searchPage&&排行::/b/{{searchPage+2}}?q={{searchKey}}\r\n更多::/c/{a,b}',
    'ruleSearchList': '-+li|tr', 'ruleSearchName': 'a@text|b@text#(甲|乙)#丙', 'ruleSearchIntroduce': '简介&题记',
    'ruleSearchNoteUrl': 'a@href', 'ruleFindList': '@CSS:#list|other', 'ruleFindName': 'span&&b@text',
    'ruleBookInfoInit': '@XPath://a|//b', 'ruleBookName': 'h1@text', 'ruleChapterUrl': 'a@href',
    'ruleChapterList': '//a|//b', 'ruleChapterName': 'text', 'ruleContentUrl': 'href', 'ruleChapterUrlNext': 'next',
    'ruleBookContent': r'$article@text', 'ruleBookContentReplace': '##foo|bar##baz',
    'ruleContentUrlNext': '@js:result + "#literal&x"',
  };
  test('旧书源对象或数组首项转换完整规则，经过本机书库再次导出仍能粘贴', () async {
    final row = pastedSource(jsonEncode(legacy), false);
    expect(pastedSource(jsonEncode([legacy, {'bookSourceUrl': 'b'}]), false), row);
    expect(row['bookSourceType'], 1);
    expect(row.containsKey('loginUrl'), isFalse);
    expect(row['customOrder'], 7);
    expect(row['enabled'], isFalse);
    expect(row['enabledExplore'], isTrue);
    expect(row['bookUrlPattern'], '/books/.*');
    expect(jsonDecode(row['header']), {'User-Agent': '测试 UA'});
    expect(row['searchUrl'], startsWith('/find,{\n'));
    expect(jsonDecode((row['searchUrl'] as String).substring('/find,'.length)),
        {'headers': '{"X":"A"}', 'charset': 'gbk', 'method': 'POST', 'body': 'q={{key}}&p={{page+1}}'});
    expect(row['exploreUrl'], '推荐::/a?p={{page}}\n排行::/b/{{page+2}}?q={{key}}\n更多::/c/<a,b>');
    expect(row['ruleSearch'], {
      'bookList': '-+li||tr', 'name': 'a@text||b@text##(甲|乙)##丙', 'intro': '简介&&题记', 'bookUrl': 'a@href',
    });
    expect(row['ruleExplore'], {'bookList': '@CSS:#list|other', 'name': 'span&&b@text'});
    expect(row['ruleBookInfo'], {'init': '@XPath://a|//b', 'name': 'h1@text', 'tocUrl': 'a@href'});
    expect(row['ruleToc'], {'chapterList': '//a|//b', 'chapterName': 'text', 'chapterUrl': 'href', 'nextTocUrl': 'next'});
    expect(row['ruleContent'], {
      'content': 'article@text', 'replaceRegex': '##foo|bar##baz', 'nextContentUrl': '@js:result + "#literal&x"',
    });
    final root = await Directory.systemTemp.createTemp('source-legacy-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    expect((await saveImportedSources(db, false, [[null, row]], assets: _SourceAssets())).saved, 1);
    final published = await db.publishedSources('bookSource', await db.allSources(false));
    final roundTrip = pastedSource(utf8.decode(sourceExportJson(published)), false);
    for (final key in ['bookSourceName', 'bookSourceType', 'enabled', 'enabledExplore', 'header', 'searchUrl',
        'exploreUrl', 'ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent']) {
      expect(roundTrip[key], row[key], reason: key);
    }
    expect(roundTrip.containsKey('ruleSearchUrl'), isFalse);
  });

  test('现代来源和 RSS 不误转，旧格式保留脚本、JSON 路径，格式错误不泄露剪贴板', () {
    final modern = {'bookSourceUrl': 'a', 'bookSourceName': 'ruleSearchUrl', 'searchUrl': 'x'};
    final rss = {'sourceUrl': 'b', 'sourceName': 'RSS', 'ruleFindUrl': 'ruleFindUrl'};
    expect(normalizeBookSource(modern), same(modern));
    expect(normalizeBookSource(rss), same(rss));
    expect(pastedSource(jsonEncode([modern, legacy]), false), modern);
    final row = normalizeBookSource({'bookSourceUrl': 'c', 'ruleSearchUrl': '<js>k=searchKey&p=searchPage</js>',
      'ruleFindUrl': '@js:result && "searchPage"', 'ruleBookContent': r'$.text'});
    expect(row['searchUrl'], '<js>k={{key}}&p={{page}}</js>');
    expect(row['exploreUrl'], '@js:result && "searchPage"');
    expect(row['ruleContent']['content'], r'$.text');
    expect(normalizeBookSource({'bookSourceUrl': 'c', 'ruleSearchUrl': 'q=searchPage-1'})['enabledExplore'], isFalse);
    for (final invalid in [{'bookSourceUrl': 1}, {'ruleSearchUrl': 'private|bad'}, {'ruleBookName': ['private']}]) {
      expect(() => normalizeBookSource({...legacy, ...invalid}),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', '旧书源格式无效')));
    }
    expect(() => pastedSource(jsonEncode({...legacy, 'ruleSearchUrl': 'private|bad'}), false),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', '书源格式不对')));
  });

  for (final rss in [false, true]) {
    test('确认导入只跳过限制名单的来源，保留原有记录和其余来源顺序 rss=$rss', () async {
      final directory = await Directory.systemTemp.createTemp('fr-source-review-');
      addTearDown(() => directory.delete(recursive: true));
      final db = await Library.open(directory.path, 'zh_CN');
      addTearDown(db.close);
      final assets = _SourceAssets();
      final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
      const original = 'https://sub.restricted.test/path';
      final saved = await saveImportedSources(db, rss, [
        [null, {key: 'https://public.test', name: '正常', 'customOrder': -1}],
      ]);
      expect(saved.saved, 1);
      expect(saved.blocked, isEmpty);
      await db.importSources(rss, false, [{key: original, name: '旧来源', 'lastUpdateTime': 24, 'customOrder': 5}]);
      final old = await db.source(rss, original);
      final imported = await saveImportedSources(db, rss, [
        [old, {key: original, name: '覆盖'}],
        [null, {key: 'https://example.test/restricted.test', name: '甲'}],
        [null, {key: 'HTTP://restricted.test', name: '受限'}],
        [null, {key: 'https://unrestricted.test', name: '乙', 'customOrder': 2}],
      ], assets: assets);
      expect(imported.saved, 2);
      expect(imported.blocked, ['覆盖', '受限']);
      expect(await db.source(rss, original), old);
      expect(await db.importVersions(rss ? 'rssSource' : 'bookSource', [old]), [24]);
      expect((await db.allSources(rss)).map((row) => row[name]), ['正常', '甲', '乙', '旧来源']);
      final blocked = await saveImportedSources(db, rss, [
        [null, {key: 'http://restricted.test/path', name: '丙'}],
      ], assets: assets);
      expect(blocked.saved, 0);
      expect(blocked.blocked, ['丙']);
      expect(await db.allSources(rss), hasLength(4));
    });
  }

  test('导入的发布时间即使恰好等于旧本机版本，也不能把旧登录态带到新来源', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('fr-import-time-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await Library.open(directory.path, 'zh_CN');
    addTearDown(db.close);
    const key = 'https://source.test';
    const row = {'bookSourceUrl': key, 'bookSourceName': '书库', 'enabledCookieJar': true, 'lastUpdateTime': 17};
    await db.reviewSources(false, [[null, row]]);
    final previous = await db.source(false, key);
    final original = await db.runtimeSource(previous);
    await saveSession(original, 'sid=fixture');
    final url = Uri.parse('$key/a');
    expect(await sourceCookie(original, url), 'sid=fixture');
    await db.reviewSources(false, [[previous, {...row, 'bookSourceName': '新版', 'lastUpdateTime': previous['lastUpdateTime']}]]);
    final current = await db.source(false, key);
    expect(await db.importVersions('bookSource', [current]), [previous['lastUpdateTime']]);
    expect(current['lastUpdateTime'], greaterThan(previous['lastUpdateTime']));
    expect(await sourceCookie(await db.runtimeSource(current), url), isNull);
    final archive = await db.backup({});
    await db.removeSource(false, current);
    await db.restore(archive);
    final restored = await db.source(false, key);
    expect(await db.importVersions('bookSource', [restored]), [previous['lastUpdateTime']]);
    expect(restored['lastUpdateTime'], isNot(previous['lastUpdateTime']));
    expect(await sourceCookie(await db.runtimeSource(restored), url), isNull);
    await db.reviewSources(false, [[restored, {...row, 'lastUpdateTime': 73}]]);
    final changed = await db.source(false, key);
    await db.restore(archive);
    expect(await db.source(false, key), changed);
    expect(await db.importVersions('bookSource', [changed]), [73]);
  });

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
        case '/legacy':
          response.write(jsonEncode([legacy]));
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

  test('多地址导入逐条转换旧书源，保留现代来源顺序，不访问配置中的链接', () => connect(() async {
    final rows = await downloadSourceList(['$base/one', '$base/legacy'], expected: 'bookSource', confirm: (_) async => true);
    expect(rows!.first, {'bookSourceUrl': 'a', 'bookSourceName': '甲'});
    expect(rows.last, pastedSource(jsonEncode(legacy), false));
    expect(requests.map((r) => r.$1), ['/one', '/legacy']);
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
