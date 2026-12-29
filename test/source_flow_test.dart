import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/change_source.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:funread_app_flutter/search_scope.dart';
import 'package:funread_app_flutter/source_session.dart';

late final String _origin;

final class _RealHttp extends HttpOverrides {}

Future<Library> _library() async {
  final directory = await Directory.systemTemp.createTemp('fr-sources-');
  addTearDown(() => directory.delete(recursive: true));
  final db = await Library.open(directory.path, 'zh_CN');
  addTearDown(db.close);
  return db;
}

final _source = {
  'bookSourceName': '测试书源',
  'bookSourceUrl': _origin,
  'enabledCookieJar': true,
  'header': {'Cookie': 'forged=1', 'Authorization': 'forged'},
  'searchUrl': '/search?q={{key}}&p={{page}}',
  'ruleSearch': {
    'checkKeyWord': '雪&月',
    'bookList': r'$.hits[*]',
    'bookUrl': r'$.url',
    'name': r'$.title',
    'author': r'$.author',
  },
  'exploreUrl': '推荐::/explore',
  'ruleExplore': {'bookList': 'a', 'bookUrl': 'href', 'name': 'text'},
  'ruleBookInfo': {'init': 'main', 'intro': 'p@text', 'tocUrl': 'a@href', 'coverUrl': 'img@src'},
  'ruleToc': {
    'chapterList': '-li',
    'chapterName': 'text',
    'chapterUrl': 'a@href',
    'isVolume': 'b@text',
    'nextTocUrl': '.next@href',
  },
  'ruleContent': {'content': 'p@text@js:title + result', 'nextContentUrl': '.next@href', 'replaceRegex': '##广告##'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  final agents = <String?>[];
  final requests = <({Uri uri, String method, String? cookie, String? authorization, String body})>[];
  late final routes = <String, String>{
    '/explore': '<a href="/book">雪月</a>',
    '/novel/index': '<main><a href="toc">章节</a><img src="../cover.png"><p>介绍</p></main>',
    '/novel/toc': '<li><a href="/two">乙</a></li><a class="next" href="page2">下页</a>',
    '/novel/page2': '<li><a href="/two">重复</a></li><li><a href="/one">甲</a></li><li><b>上卷</b></li>',
    '/one': '<p>广告起</p><a class="next" href="/part2">下页</a>',
    '/part2': '<p>终</p><a class="next" href="/two">下章</a>',
    '/two': '<p>禁止串章</p>',
    '/script': '脚本回包',
    '/images': '<main><img src="/a"></main><a href="i/2"></a><a href="i/3"></a>',
    '/i/2': '<main><img src="b"></main><a href="/two"></a>',
    '/i/3': '<main><img src="c"></main>',
    '/art': '<main>广告山😀<img data-src="/图.png" src="/loader">河<img src="file:///bad" alt="舟"></main>'
        '<a href="i/more">下页</a>',
    '/i/more': '<main>雪<img src="winter.png"><img src="winter.png">夜</main>',
    '/cycle1': '<p>一</p><a class="next" href="cycle2"></a>',
    '/cycle2': '<p>二</p><a class="next" href="cycle1"></a>',
    '/feed':
        '<ul><li><a href="article">标题</a><img src="/cover"><em>摘要</em></li></ul>'
        '<a class="next" href="more">下一页</a>',
    '/more':
        '<ul><li><a href="article">重复标题</a></li><li><a href="second">第二篇</a></li></ul>'
        '<a class="next" href="feed">返回</a>',
    '/article': '<main>新闻正文</main>',
    '/rss':
        '<rss version="2.0"><channel><title>摘录</title><item><title>文章</title>'
        '<link>$_origin/article</link><description>摘要</description></item></channel></rss>',
    '/login': 'sid=fixture',
    '/dict': '{"meaning":"<p>雪花</p>"}',
  };
  setUpAll(() async {
    final directory = await Directory.systemTemp.createTemp('fr-source-tls-');
    addTearDown(() => directory.delete(recursive: true));
    final key = '${directory.path}/key.pem';
    final cert = '${directory.path}/cert.pem';
    final generated = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-days',
      '1',
      '-subj',
      '/CN=127.0.0.1',
      '-addext',
      'subjectAltName=IP:127.0.0.1,DNS:127.0.0.1',
      '-keyout',
      key,
      '-out',
      cert,
    ]);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    SecurityContext.defaultContext.setTrustedCertificates(cert);
    server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain(cert)
        ..usePrivateKey(key),
    );
    _origin = 'https://127.0.0.1:${server.port}';
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      agents.add(request.headers.value(HttpHeaders.userAgentHeader));
      final uri = request.uri;
      requests.add((
        uri: uri,
        method: request.method,
        cookie: request.headers.value('cookie'),
        authorization: request.headers.value('authorization'),
        body: await utf8.decoder.bind(request).join(),
      ));
      final response = request.response;
      response.headers.contentType = ContentType.html;
      switch (uri.path) {
        case final path when path.startsWith('/bookProgress/') && request.method == 'PUT':
          response.statusCode = request.headers.value('if-none-match') == '*' ? 201 : 412;
        case '/funread/' when request.method == 'PROPFIND':
          response.statusCode = 207;
          response.write('<multistatus xmlns="DAV:"><response><href>/funread/backup.zip</href>'
              '<getlastmodified>Thu, 01 Jan 1970 00:03:00 GMT</getlastmodified></response></multistatus>');
        case '/bookProgress/':
          response.statusCode = 405;
        case '/search' when request.method == 'POST':
          response.write('{}');
        case '/search':
          if (uri.query.startsWith('q=%D1%A9+')) {
            response.add([...ascii.encode('{"hits":[{"title":"'), 0xd1, 0xa9,
              ...ascii.encode(' A","url":"/book","author":"1"}]}')]);
            break;
          }
          response.write(
            jsonEncode({
              'hits': [
                {'url': '/book', 'title': uri.queryParameters['q'], 'author': uri.queryParameters['p']},
              ],
            }),
          );
        case '/book':
          response.statusCode = 302;
          response.headers.set('location', '/novel/index');
        case '/cross':
          response.statusCode = 307;
          response.headers.set('location', 'https://127.0.0.1:1/private');
        case '/图.png' || '/%E5%9B%BE.png' || '/i/winter.png':
          response.headers.contentType = ContentType('image', 'png');
          response.add([1, 2, 3]);
        default:
          final body = routes[uri.path];
          if (body == null) {
            response.statusCode = 404;
          } else {
            response.write(body);
          }
      }
      await response.close();
    });
  });
  setUp(() {
    agents.clear();
    requests.clear();
    FlutterSecureStorage.setMockInitialValues({});
  });
  Future<void> connect(Future<void> Function() run) => HttpOverrides.runWithHttpOverrides(
    run,
    _RealHttp(),
  );

  test('article narration falls back to a summary and skips markup and scripts', () {
    final body = articleBody({'content': '  ', 'description': '<p>一&amp;二</p><script>ignore()</script><p>三</p>'});
    expect(articleSpeech(body).join().replaceAll(RegExp(r'\s'), ''), '一&二三');
    expect(articleBody({'content': '正文', 'description': '摘要'}), '正文');
    expect(articleBody(null), isEmpty);
  });

  test('confirmed login sends one POST without saved cookies and refuses even same-origin redirects',
      () => connect(() async {
    final source = {..._source, #session: true, 'lastUpdateTime': 1};
    await saveSession(source, 'sid=previous');
    const options = ',{"method":"POST","body":"user=reader&pass=fixture"}';
    expect(await submitLogin(source, '/login$options'), 'sid=fixture');
    final login = requests.single;
    expect(login.method, 'POST');
    expect(login.body, 'user=reader&pass=fixture');
    expect(login.cookie, isNull);
    expect(login.authorization, isNull);
    await expectLater(submitLogin(source, '/book$options'), throwsFormatException);
    await expectLater(submitLogin(source, '/cross$options'), throwsFormatException);
    expect(requests.map((row) => row.uri.path), ['/login', '/book', '/cross']);
  }));

  test('封面规则解析相对图片地址并拒绝非网页地址', () => connect(() async {
    expect(await lookupCover('$_origin/novel/index', 'img@src', '月'), '$_origin/cover.png');
    await expectLater(lookupCover('file:///data/private', 'img@src', '月'), throwsFormatException);
  }));

  test('用户代理可设置，书源请求头优先', () => connect(() async {
    addTearDown(() => sourceUserAgent = defaultUserAgent);
    sourceUserAgent = 'Reader/1';
    await sourceDocument('$_origin/script');
    await onlineResults({..._source, 'header': {'User-Agent': 'Source/2'}}, _source['searchUrl'] as String, key: '月');
    expect(agents, ['Reader/1', 'Source/2']);
  }));

  test('WebDAV only syncs opted-in accounts and never uploads during opening', () async {
    final db = await _library();
    final path = '${db.directoryPath}/books/one/book.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('第一章\n水\n第二章\n月');
    await db.importLocal(path, 'moon.txt');
    final book = (await db.books()).single;
    final String url = book['bookUrl'];
    final account = ['https://127.0.0.1:${server.port}', 'user', 'pass'];
    FlutterSecureStorage.setMockInitialValues({'funread.webdav': jsonEncode(account)});
    await syncSavedBook(db, url, opening: false);
    expect(requests, isEmpty);
    FlutterSecureStorage.setMockInitialValues({'funread.webdav': jsonEncode([...account, true])});
    await HttpOverrides.runWithHttpOverrides(() async {
      await syncSavedBook(db, url, opening: true);
      expect(requests.map((r) => r.method), ['GET']);
      final name = requests.single.uri.path;
      expect(name, '/bookProgress/${progressFile(book)}');
      await syncSavedBook(db, url, opening: false);
      expect(requests.map((r) => r.method), ['GET', 'MKCOL', 'GET', 'PUT']);
      requests.clear();
      await syncSavedBook(db, url, opening: true, resumed: true);
      expect(requests, isEmpty);
      FlutterSecureStorage.setMockInitialValues({
        'funread.webdav': jsonEncode([...account, true, 'funread', '手机', true]),
      });
      await syncSavedBook(db, url, opening: true, resumed: true);
      expect(requests.single.method, 'GET');
      expect(requests.single.uri.path, '/funread$name');
      requests.clear();
      expect(await checkSavedBackups(0), isNull);
      expect(requests, isEmpty);
      FlutterSecureStorage.setMockInitialValues({
        'funread.webdav': jsonEncode([...account, false, 'funread', '手机', false, true]),
      });
      expect(await checkSavedBackups(0), ('backup.zip', 180000));
      expect(requests.single.method, 'PROPFIND');
    }, _RealHttp());
  });

  test('本地 HTTP 订阅可以访问列表、重定向和同站脚本，不发送会话凭据', () async {
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => local.close(force: true));
    final base = 'http://127.0.0.1:${local.port}';
    final source = {'sourceUrl': base, 'sourceName': '局域网', 'ruleArticles': 'li',
      'ruleTitle': 'a@text', 'ruleLink': 'a@href', #session: true, 'enabledCookieJar': true};
    local.listen((request) async {
      expect(request.headers.value('cookie'), isNull);
      if (request.uri.path == '/start') {
        await request.response.redirect(Uri.parse('$base/feed'));
        return;
      }
      request.response.headers.contentType = ContentType.html;
      request.response.write(request.uri.path == '/feed' ? '<li><a href="/book">内网书单</a></li>' : '测试');
      await request.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final page = await subscriptionPage(source, '本地', '/start');
      expect(page.items.single['title'], '内网书单');
      expect(page.items.single['link'], '$base/book');
      expect(await evaluateSource(source, (s) => sourceUrlRule("@js:java.ajax('/check')", s, '', 1)), '测试');
    }, _RealHttp());
  });

  test('导入后从书源范围搜中文书名，GET 和 POST 按 GBK 编码，结果可打开详情', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [
      {..._source, 'enabled': true, 'searchUrl': '/search?q={{key}}&p={{page}},{"charset":"gbk"}'},
    ]);
    const term = '雪 A';
    await db.saveQuery(term);
    final sources = (await db.allSources(false)).where(const SearchScope().accepts);
    final source = await db.runtimeSource(sources.single);
    final row = (await onlineResults(source, source['searchUrl'], key: term)).single;
    expect(requests.single.uri.query, 'q=%D1%A9+A&p=1');
    expect(row['name'], term);
    await db.cacheCandidates(source, term, [row]);
    expect((await db.candidates(term)).single['bookUrl'], row['bookUrl']);
    await db.changeSources(false, [sources.single], '禁用');
    expect(await db.candidates(term), isEmpty);
    final groups = await searchGroups(term, db.precisionSearch, [[row['name'], row['author'], row['origin']]]);
    expect(groups, [[0]]);
    expect((await onlineDetails(source, row))['intro'], '介绍');
    await sourceDocument('/search,{"method":"post","charset":"gb18030","body":"q={{key}}"}',
        source: source, key: term, template: true);
    expect(requests.last.method, 'POST');
    expect(requests.last.body, 'q=%D1%A9+A');
  }));

  test('自动换源只在书源丢失时尝试，同名同作者且当前章获取成功才切换', () => connect(() async {
    final db = await _library();
    final old = '$_origin/old';
    await db.importSources(false, false, [_source, {..._source, 'bookSourceUrl': old}]);
    final source = await db.source(false, old);
    final book = {'bookUrl': old, 'origin': old, 'name': '雪月', 'author': '作者：1', 'tocUrl': '$_origin/novel/toc'};
    await db.onlineBook(book, [
      {'url': '$_origin/old/intro', 'title': '序', 'volume': false, 'vip': false, 'pay': false},
      {'url': '$_origin/old/one', 'title': '甲', 'volume': false, 'vip': false, 'pay': false},
    ], source['lastUpdateTime']);
    final saved = (await db.book(old))!;
    await openReader(db, 'text', old, recover: (_) => fail('原书源仍在时不应换源'));
    await db.removeSource(false, source);
    expect(await automaticSource(db, saved, () => false), isNull);
    expect(requests, isEmpty);
    expect(await automaticSource(db, {...saved, 'author': '其他作者'}, () => true), isNull);
    expect(requests.single.uri.path, '/search');
    final first = routes.remove('/one')!;
    try {
      expect(await automaticSource(db, saved, () => true), isNull);
      expect(requests.last.uri.path, '/one');
      expect(await db.book(old), isNotNull);
    } finally {
      routes['/one'] = first;
    }
    await db.progress(saved, (await db.directory(old)).last, 0, DateTime.now().millisecondsSinceEpoch);
    final state = await openReader(db, 'text', old, recover: (current) async {
      final match = (await automaticSource(db, current, () => true))!;
      await db.switchOnline(current, match.book, match.chapters, match.source['lastUpdateTime']);
      return match.book['bookUrl'];
    });
    expect(state['book']['origin'], _origin);
    expect(state['index'], 1);
    expect(state['chapter']['title'], '甲');
    expect(requests.last.uri.path, '/part2');
    expect(await db.book(old), isNull);
  }));

  test('未入架试读可读正文，退出丢弃后可重试，保留后不可被旧退出动作删除', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final result = (await onlineResults(source, source['searchUrl'], key: '雪月')).single;
    final data = await onlineDetails(source, {...result, 'kind': '小说', 'wordCount': '三万字'});
    final rows = await onlineDirectory(source, data);
    final String url = data['bookUrl'];
    await db.previewOnline(data, rows, source['lastUpdateTime']);
    final trial = (await db.book(url))!;
    expect(trial['type'] & 1024, 1024);
    expect(await db.books(), isEmpty);
    expect(await db.search('雪月'), isEmpty);
    expect(await db.searchKeys(), isEmpty);
    expect(await db.lastRead(), isNull);
    final toc = await db.directory(url);
    expect(await chapterText(db, trial, source, toc, 1), '甲起\n甲终');
    await db.finishPreview(trial, false);
    expect(await db.book(url), isNull);
    expect(await db.directory(url), isEmpty);
    await db.previewOnline(data, rows, source['lastUpdateTime']);
    final again = (await db.book(url))!;
    await db.finishPreview(again, true);
    await expectLater(db.finishPreview(again, false), throwsFormatException);
    final saved = (await db.books()).single;
    expect(saved['type'], 8);
    expect(saved['kind'], '小说');
    expect(saved['wordCount'], '三万字');
    expect(await db.searchKeys(), containsAll([url, '雪月', '雪月-1']));
    expect((await db.search('雪月')).single['bookUrl'], url);
  }));

  test('试读换源跟随相同章节，旧的退出请求不能误删新版本', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.source(false, _origin);
    final int version = source['lastUpdateTime'];
    Map row(String title) => {'url': '$_origin/$title', 'title': title, 'volume': false, 'vip': false, 'pay': false};
    final book = {'bookUrl': '$_origin/a', 'tocUrl': '$_origin/toc', 'origin': _origin, 'name': '来信', 'author': '林舟'};
    final entries = [row('第一章 山路'), row('第二章 渡口')];
    final alternate = [row('序言'), row('第一章 山路'), row('第２章 渡口【修订】')];
    expect(await db.sourceChapter(1, 0, '第二章 渡口', alternate), 2);
    for (final keep in [false, true]) {
      await db.previewOnline(book, entries, version);
      final old = (await db.book(book['bookUrl']!))!;
      final chapter = (await db.directory(book['bookUrl']!)).last;
      await db.progress(old, chapter, 13, DateTime.now().millisecondsSinceEpoch);
      await db.bookmark(chapter, 4, '渡口', '重读');
      final replacement = {...book, 'bookUrl': '$_origin/b', 'author': '作者：林舟'};
      await db.switchOnline(old, replacement, alternate, version);
      expect(await db.book(book['bookUrl']!), isNull);
      expect(await db.books(), isEmpty);
      await expectLater(db.finishPreview(old, false), throwsFormatException);
      final switched = (await db.book(replacement['bookUrl']!))!;
      expect(switched['durChapterIndex'], 2);
      expect(switched['durChapterPos'], 13);
      expect((await db.marks(switched)).last['chapterIndex'], 2);
      expect(await db.hasChapterEdits(switched['bookUrl']), isFalse);
      await db.finishPreview(switched, keep);
      expect((await db.book(switched['bookUrl'])) != null, keep);
    }
  }));

  test('内网书籍变量在详情、目录和正文独立于源变量，写入校验旧值', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    await db.saveVariable(_origin, '', '本源');
    final source = await db.runtimeSource(await db.source(false, _origin));
    final result = (await onlineResults(source, source['searchUrl'], key: '雪', page: 1)).single;
    final configured = {
      ...source,
      'ruleBookInfo': {'init': 'main', 'intro': 'p@text@js:book.getVariable("custom") + result', 'tocUrl': 'a@href'},
      'ruleToc': {..._source['ruleToc'] as Map, 'chapterName': 'text@js:book.getVariable("custom") + result'},
      'ruleContent': {'content': 'p@text@js:source.getVariable() + book.getVariable("custom") + result'},
    };
    final book = await onlineDetails(configured, {...result, 'variable': '{"custom":"本书"}'});
    expect(book['intro'], '本书介绍');
    final rows = await onlineDirectory(configured, book);
    expect(rows[1]['title'], '本书甲');
    await db.onlineBook(book, rows, source['lastUpdateTime']);
    final saved = (await db.book(book['bookUrl']))!;
    await db.saveBookVariable(saved, '新版');
    await expectLater(db.saveBookVariable(saved, '过期'), throwsFormatException);
    final current = (await db.book(book['bookUrl']))!;
    final chapters = await db.directory(book['bookUrl']);
    final text = await chapterText(db, current, configured, chapters, 1);
    expect(text, startsWith('本源新版'));
    await db.saveBookVariable(current, '');
    expect(jsonDecode((await db.book(book['bookUrl']))!['variable']), isNot(contains('custom')));
    expect(await db.sourceVariable(_origin), '本源');
  }));

  test(
    'search, discovery, redirects, reverse TOC, chapter cache and replacement rules work together',
    () => connect(() async {
      final db = await _library();
      await db.importSources(false, false, [_source]);
      final source = await db.runtimeSource(await db.source(false, _origin));
      await saveSession(source, 'session=test');
      final result = (await onlineResults(source, source['searchUrl'], key: '雪&月', page: 2)).single;
      expect([result['name'], result['author'], result['bookUrl']], ['雪&月', '2', '$_origin/book']);
      expect(requests.single.cookie, 'session=test');
      expect(requests.single.authorization, isNull);
      final book = await onlineDetails(source, result);
      expect(
        [book['intro'], book['tocUrl'], book['coverUrl']],
        ['介绍', '$_origin/novel/toc', '$_origin/cover.png'],
      );
      final rows = await onlineDirectory(source, book);
      expect(rows.map((row) => row['title']), ['上卷', '甲', '乙']);
      expect(rows.first['volume'], isTrue);
      await db.onlineBook(book, rows, source['lastUpdateTime']);
      final saved = (await db.book(book['bookUrl']))!;
      final chapters = await db.directory(book['bookUrl']);
      expect(await chapterText(db, saved, source, chapters, 1), '甲起\n甲终');
      expect(await db.cachedText(chapters[1]), '甲起\n甲终');
      await db.importRules('replaceRule', [
        {'name': '净化', 'pattern': '起', 'replacement': '始', 'isRegex': false},
      ]);
      expect(await chapterText(db, saved, null, chapters, 1), '甲始\n甲终');
      const checks = {'search': true, 'discover': true, 'info': true, 'chapters': true, 'content': true};
      await checkSource(source, false, checks, () => true);
      final log = await debugSource(source, false, '雪&月').toList();
      expect(log.last, '甲起\n甲终');
      expect(requests.map((r) => r.uri.path), contains('/explore'));
      expect(requests.map((r) => r.uri.path), isNot(contains('/two')));
      await prefetchChapters(db, saved, source, chapters, 1, 0, () => true);
      await prefetchChapters(db, saved, source, chapters, 1, 10, () => false);
      for (final key in ['isVip', 'isPay']) {
        await prefetchChapters(db, saved, source, [...chapters.take(2), {...chapters.last, key: 1}], 1, 1, () => true);
      }
      expect(await db.cachedText(chapters.last), isNull);
      await prefetchChapters(db, saved, source, chapters, 1, 1, () => true);
      expect(await db.cachedText(chapters.last), '乙禁止串章');
      await prefetchChapters(db, saved, source, chapters, 1, 10, () => true);
      expect(requests.where((r) => r.uri.path == '/two'), hasLength(1));
      expect(requests.every((r) => r.cookie == 'session=test'), isTrue);
      await chapterSource(db, saved, source, chapters, 1, refresh: ChapterRefresh.current);
      expect(await db.cachedText(chapters.last), '乙禁止串章');
      await expectLater(chapterSource(db, saved, {...source, 'lastUpdateTime': -1}, chapters, 1,
          refresh: ChapterRefresh.all), throwsFormatException);
      expect(await db.cachedText(chapters.last), '乙禁止串章');
      await chapterSource(db, saved, source, chapters, 1, refresh: ChapterRefresh.after);
      expect(await db.cachedText(chapters.last), isNull);
      expect(await db.cachedText(chapters[1]), '甲起\n甲终');
    }),
  );

  test(
    'session isolation, POST options and redirects hold through the HTTPS client',
    () => connect(() async {
      final source = {..._source, #session: true, 'lastUpdateTime': 1};
      await saveSession(source, 'id=x');
      await sourceDocument('/script,{"method":"POST","body":"key=1"}', source: source, template: true);
      expect((requests.single.method, requests.single.body, requests.single.cookie), ('POST', 'key=1', 'id=x'));
      await expectLater(sourceDocument('/cross', source: source), throwsFormatException);
      await expectLater(
        sourceDocument('/cross,{"method":"POST","body":"key=1"}', template: true, source: _source),
        throwsFormatException,
      );
      final value = await evaluateSource(
        source,
        (input) => sourceUrlRule("@js:java.ajax('/script')", input, '', 1),
      );
      expect(value, '脚本回包');
      final connected = await evaluateSource(
        source,
        (input) => sourceUrlRule(
          "@js:java.ajaxAll(['/script','/script']).map(r=>r.code()+'-'+r.body()+'-'+r.headers().get('Set-Cookie')).join('|')",
          input, '', 1,
        ),
      );
      expect(connected, '200-脚本回包-null|200-脚本回包-null');
      expect(requests.last.cookie, isNull);
      await sourceDocument('/script', source: {...source, 'lastUpdateTime': 2});
      expect(requests.last.cookie, isNull);
      await saveSession(source, null);
      await sourceDocument('/script', source: source);
      expect(requests.last.cookie, isNull);
    }),
  );

  test('网络书插图按分页网址和 UTF-16 位置缓存，编辑独立，离线后不需书源', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source,
      'ruleContent': {'content': 'main@html', 'nextContentUrl': 'a@href', 'replaceRegex': '##广告##'},
    }]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final book = await onlineDetails(source, (await onlineResults(source, source['searchUrl'], key: '雪')).single);
    final entries = await onlineDirectory(source, book);
    entries[1]['url'] = '$_origin/art';
    await db.onlineBook(book, entries, source['lastUpdateTime']);
    final url = book['bookUrl'];
    final saved = (await db.book(url))!, rows = await db.directory(url);
    final page = await chapterSource(db, saved, source, rows, 1);
    expect(page.text, '山😀河舟\n雪夜');
    expect(page.images, [Uri.parse('$_origin/图.png').toString(), '$_origin/i/winter.png', '$_origin/i/winter.png']);
    expect(page.anchors, [3, 7, 7]);
    expect(await db.pictureChapters(url), {1});
    expect(await db.cachedText(rows[1]), page.text);
    await cacheMediaChapter(db, source, rows[1], book: saved, audio: false, page: page,
        live: () => true, cancel: (_) {});
    final files = (await savedMedia(db, url, index: 1))[1]!;
    expect(files.count, 3);
    expect(await files.file(2).readAsBytes(), [1, 2, 3]);
    requests.clear();
    expect((await chapterSource(db, saved, null, rows, 1)).images, page.images);
    expect(await chapterText(db, saved, null, rows, 1), page.text);
    await db.editChapter(rows[1], null, rows[1]['title'], '改写');
    expect((await chapterSource(db, saved, null, rows, 1)).images, isEmpty);
    await db.editChapter(rows[1], '改写', rows[1]['title'], null);
    expect((await chapterSource(db, saved, null, rows, 1)).anchors, page.anchors);
    expect(requests, isEmpty);
    await db.clearText(url);
    await cleanMedia(db);
    expect(await files.file(2).exists(), isFalse);
  }));

  test(
    'indexed media pages keep order and cyclic chapter links are bounded',
    () => connect(() async {
      final source = {
        ..._source,
        'ruleContent': {'content': 'main@html', 'nextContentUrl': 'a@href'},
      };
      final images = await onlineMedia(
        source,
        {'url': '$_origin/images'},
        audio: false,
        nextChapter: '$_origin/two',
      );
      expect(images, ['$_origin/a', '$_origin/i/b', '$_origin/i/c']);
      await expectLater(
        onlineChapter(_source, {'url': '$_origin/cycle1', 'title': '章'}, null),
        throwsFormatException,
      );
      expect(requests.map((r) => r.uri.path), ['/images', '/i/2', '/i/3', '/cycle1', '/cycle2']);
    }),
  );

  test(
    'cancelling a queued request leaves the active source reservation intact',
    () => connect(() async {
      final key = '$_origin/limited';
      final slot = {'action': 'rate', 'key': key, 'rule': '30000'};
      expect(sourcePolicy(slot)['release'], isTrue);
      try {
        late void Function() cancel;
        final image = sourceImage('/cover', {
          'bookSourceUrl': key,
          'concurrentRate': '30000',
        }, cancel: (stop) => cancel = stop);
        final cancelled = expectLater(image, throwsA(isA<HttpException>()));
        cancel();
        await cancelled;
        expect(sourcePolicy(slot)['delay'], 30000);
        expect(requests, isEmpty);
      } finally {
        sourcePolicy({'action': 'rate', 'key': key});
      }
    }),
  );

  test(
    'feed and article rules resolve links, persist favorites and return dictionary text',
    () => connect(() async {
      final db = await _library();
      final feed = '$_origin/feed';
      await db.importSources(true, false, [
        {
          'sourceName': '订阅',
          'sourceUrl': feed,
          'ruleArticles': 'li',
          'ruleTitle': 'a@text',
          'ruleLink': 'a@href',
          'ruleImage': 'img@src',
          'ruleDescription': 'em@text',
          'ruleNextPage': '.next@href',
          'ruleContent': 'main@text@js:rssArticle.title + result',
        },
      ]);
      final source = await db.runtimeSource(await db.source(true, feed));
      final page = await subscriptionPage(source, '新闻', feed);
      expect(page.items.single['image'], '$_origin/cover');
      expect(page.items.single['description'], '摘要');
      expect(page.next, '$_origin/more');
      final cursor = await db.saveArticles(source, '新闻', page.items, paged: true, next: page.next);
      final more = await subscriptionPage(source, '新闻', cursor.last, previous: [page.url]);
      expect(more.next, isNull);
      await db.saveArticles(source, '新闻', more.items, paged: true, after: cursor.first);
      expect((await db.articles(feed, '新闻')).map((row) => row['title']), ['标题', '第二篇']);
      final link = '$_origin/article';
      final article = (await db.article(feed, link))!;
      final body = await articleText(source, article);
      expect(body, '标题新闻正文');
      await db.articleContent(source, link, body);
      await db.readArticle(link, article['title']);
      await db.starArticle(feed, link);
      expect((await db.articles(feed, '新闻')).first['read'], isTrue);
      expect((await db.favorite(feed, link))!['content'], body);
      await db.articleSettings(source, 0);
      expect((await db.source(true, feed))['articleStyle'], 1);
      await expectLater(db.articleSettings(source, 0, clear: true), throwsFormatException);
      await db.articleSettings(source, 1, clear: true);
      expect(await db.articles(feed, '新闻'), isEmpty);
      expect((await db.favorite(feed, link))!['content'], body);
      expect((await db.rssHistory()).single['record'], link);
      await checkSource(source, true, {}, () => true);
      final numbered = {...source, 'ruleNextPage': 'PAGE'};
      final first = await subscriptionPage(numbered, '新闻', '/feed?p={{page}}');
      expect(requests.last.uri.queryParameters['p'], '1');
      await subscriptionPage(numbered, '新闻', first.next!, previous: [first.url]);
      expect(requests.last.uri.queryParameters['p'], '2');
      expect((await subscribe({'sourceUrl': '$_origin/rss'}, '', '$_origin/rss')).single['title'], '文章');
      expect(
        await dictionaryLookup({'urlRule': '$_origin/dict?q={{key}}', 'showRule': r'$.meaning'}, '雪&月'),
        '雪花',
      );
      expect(requests.last.uri.queryParameters['q'], '雪&月');
    }),
  );
}
