import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app/api.dart';
import 'package:funread_app/change_source.dart';
import 'package:funread_app/check_source.dart' show SourceCheckBatch, SourceCheckRun;
import 'package:funread_app/library_backup.dart';
import 'package:funread_app/library_offline.dart';
import 'package:funread_app/manga_cache.dart';
import 'package:funread_app/library_web.dart';
import 'package:funread_app/source_reader.dart';
import 'package:funread_app/search_scope.dart';
import 'package:funread_app/source_session.dart';
import 'package:funread_app/speech_stream.dart';
import 'package:funread_app/transfers.dart';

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
    'updateTime': 'a@data-at',
    'isVolume': 'b@text',
    'nextTocUrl': '.next@href',
  },
  'ruleContent': {'content': 'p@text@js:title + result', 'nextContentUrl': '.next@href', 'replaceRegex': '##广告##'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  Completer<void>? speechTail;
  final agents = <String?>[];
  final requests = <({Uri uri, String method, String? cookie, String? authorization, String body})>[];
  late final routes = <String, String>{
    '/covers': '<li><a href="/a">雪 作者：林</a><b>作者：林 著</b><img src="/a.png"><i>12420</i></li>'
        '<li><a href="/a">旧版</a></li><li><a href="/b">月</a><img src="file:///private"></li>',
    '/direct': '<main><h1>春 林 著</h1><b>作者：林</b><i>10000</i><a href="toc">目录</a></main>',
    '/explore': '<a href="/book">雪月</a>',
    '/novel/index': '<main><a href="toc">章节</a><img src="../cover.png"><p>介绍</p></main>',
    '/novel/toc': '<li><a href="/two" data-at="昨天" data-vip="1" data-pay="NO">乙</a></li>'
        '<a class="next" href="page2">下页</a>',
    '/novel/page2': '<li><a href="/two">重复</a></li><li><a href="/one">甲</a></li><li><b>上卷</b></li>',
    '/one': '<p>广告起</p><a class="next" href="/part2">下页</a>',
    '/part2': '<p>终</p><a class="next" href="/two">下章</a>',
    '/two': '<p>禁止串章</p>',
    '/script': '脚本回包',
    '/images': '<main><img src="/a"></main><a href="i/2"></a><a href="i/3"></a>',
    '/audio-content': '<audio src="/track.mp3?ticket=temporary"></audio>',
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
    '/definition': '<div id="cy"><span class="title">隐藏</span><b>白雪</b><br>'
        '<a href="/full">更多</a><a href="file:///private">无效</a>'
        '<script>tracker</script><img src="/tracker" /></div>'
        '<div id="poem-list-items"><i>秋月</i><span id="copyright">取消</span></div>',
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
        case '/cookie/rotate':
          response.statusCode = 302;
          response.headers
            ..add('Set-Cookie', 'sid=renewed; Path=/; Max-Age=120; Secure; HttpOnly')
            ..add('Set-Cookie', 'visit=once; Secure')
            ..set('location', '/cookie/read');
        case '/cookie/read':
          response.write('<p>当前页面</p>');
        case '/cookie/remove':
          response.headers
            ..add('Set-Cookie', 'sid=; Path=/; Max-Age=0')
            ..add('Set-Cookie', 'visit=; Max-Age=0');
          response.write('<p>已注销</p>');
        case '/page.png':
          response.headers.contentType = ContentType('image', 'png');
          response.add([...base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='), requests.length]);
        case '/speech/retry':
          response.statusCode = 307;
          response.headers.set('location', '/speech/live');
        case '/speech/redirect':
          response.statusCode = 302;
          response.headers.set('location', '/speech/live');
        case '/speech/json':
          response.headers.contentType = ContentType.json;
          response.write('{"error":"private"}');
        case '/speech/live' || '/speech/ogg' || '/speech/cancel':
          response.bufferOutput = false;
          response.headers.contentType = ContentType('audio', uri.path == '/speech/ogg' ? 'ogg' : 'mpeg');
          response.contentLength = 5;
          response.add([11, 22, 33]);
          await response.flush();
          if (uri.path == '/speech/cancel') {
            // Leave the response open until the client disconnects.
            return;
          }
          await speechTail?.future;
          response.add([44, 55]);
        case '/speech/empty':
          response.headers.contentType = ContentType('audio', 'mpeg');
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
    speechTail = null;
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

  test('自动漫画缓存按登录状态区分，同一本书更换账号或退出后不读取其他账号页面', () => connect(() async {
    final db = await _library();
    final source = {..._source, #session: true, 'lastUpdateTime': 1};
    Future<int> page() async => (await mangaImage(db, '漫画', '章节', '$_origin/page.png', source)).last;
    expect(await page(), 1);
    await saveSession(source, 'sid=first');
    expect(await page(), 2);
    expect(await page(), 2);
    await saveSession(source, 'sid=second');
    expect(await page(), 3);
    await saveSession(source, null);
    expect(await page(), 1);
    expect(requests.map((request) => request.cookie), [null, 'sid=first', 'sid=second']);
  }));

  test('流式朗读先交付首批语音并保持单次 POST，播放器重试不会重复发送文本', () => connect(() async {
    final tail = speechTail = Completer<void>();
    addTearDown(() {
      if (!tail.isCompleted) tail.complete();
    });
    final engine = {
      'name': '示例',
      'url': '$_origin/speech/ogg,{"method":"POST","body":"text={{speakText}}&rate={{speakSpeed}}"}',
      'header': {'Cookie': 'private', 'Authorization': 'private'},
      'contentType': 'audio/ogg',
    };
    final source = OnlineSpeechStream(engine, 'hello', 12);
    await expectLater(source.request(4), throwsFormatException);
    final audio = await source.request(0);
    expect(audio.rangeRequestsSupported, false);
    expect(audio.contentType, 'audio/ogg');
    expect(audio.contentLength, isNull);
    expect(requests, isEmpty);
    final chunks = StreamIterator(audio.stream);
    expect(await chunks.moveNext().timeout(const Duration(seconds: 10), onTimeout: () =>
        fail('首段音频未到达，服务收到 ${requests.length} 次请求，源错误 ${source.failure}')), true);
    expect(chunks.current, [11, 22, 33]);
    expect(requests.single.method, 'POST');
    expect(requests.single.body, 'text=hello&rate=12');
    expect(requests.single.cookie, isNull);
    expect(requests.single.authorization, isNull);
    await expectLater(source.request(), throwsFormatException);
    tail.complete();
    expect(await chunks.moveNext(), true);
    expect(chunks.current, [44, 55]);
    expect(await chunks.moveNext(), false);
    expect(source.failure, isNull);
    expect(requests.length, 1);
    expect(await onlineSpeech(engine, 'hello', 12, (_) {}), [11, 22, 33, 44, 55]);
  }));

  test('朗读登录与同源书源、其他引擎和新版本隔离，重定向不再附带登录头', () => connect(() async {
    final engine = {
      'id': 82, 'lastUpdateTime': 300, 'name': '测试',
      'url': '$_origin/speech/live,{"method":"POST","body":"text={{speakText}}"}',
      'loginUrl': '$_origin/login', 'enabledCookieJar': true,
      'header': {'Cookie': 'forged=bad', 'Authorization': 'private'},
    };
    final login = speechLoginSource(engine)!;
    final feed = {'sourceUrl': _origin, 'enabledCookieJar': true, 'lastUpdateTime': 300, #session: true};
    await saveSession(feed, 'sid=feed');
    Future<void> speak([Map? changes]) async {
      final data = await onlineSpeech({...engine, ...?changes}, 'fixture', 10, (_) {});
      expect(data, [11, 22, 33, 44, 55]);
    }
    await speak();
    await saveSession(login, 'sid=voice');
    await speak();
    await speak({'id': 83});
    await speak({'lastUpdateTime': 301});
    await speak({'loginUrl': ''});
    await speak({'url': '$_origin/speech/redirect'});
    expect(requests.map((r) => r.cookie), [null, 'sid=voice', null, null, null, 'sid=voice', null]);
    expect(requests.every((r) => r.authorization == null), isTrue);
    expect(await sourceCookie(feed, Uri.parse(_origin)), 'sid=feed');
    await saveSession(login, null);
    await speak();
    expect(requests.last.cookie, isNull);
  }));

  test('下载与流式合成均检查类型和登录脚本，不向播放器交付错误内容', () => connect(() async {
    final engine = {
      'id': 81, 'lastUpdateTime': 88, 'name': '测试', 'url': '$_origin/speech/live',
      'contentType': 'audio/(mpeg|wav)',
      'loginCheckJs': 'result.headers().get("Content-Type") == "audio/mpeg" ? result : false',
    };
    expect(await onlineSpeech(engine, 'fixture', 10, (_) {}), [11, 22, 33, 44, 55]);
    for (final row in [
      {...engine, 'url': '$_origin/speech/json', 'contentType': '.*'},
      {...engine, 'url': '$_origin/article', 'contentType': ''},
      {...engine, 'contentType': 'audio/ogg'},
      {...engine, 'contentType': '('},
      {...engine, 'loginCheckJs': 'false'},
    ]) {
      final chunks = <List<int>>[];
      await expectLater(onlineSpeech(row, 'fixture', 10, (_) {}), throwsFormatException);
      await expectLater(streamOnlineSpeech(row, 'fixture', 10, (_) {}, (chunk) async => chunks.add(chunk)),
          throwsFormatException);
      expect(chunks, isEmpty);
    }
  }));

  test('朗读中途取消不等待剩余内容，同站 307 也不能重复提交正文', () => connect(() async {
    OnlineSpeechStream voice(String path) => OnlineSpeechStream({
      'name': '测试',
      'url': '$_origin/speech/$path,{"method":"POST","body":"text={{speakText}}"}',
    }, 'private', 10);
    final playing = voice('cancel');
    final chunks = StreamIterator((await playing.request()).stream);
    expect(await chunks.moveNext().timeout(const Duration(seconds: 10)), true);
    expect(chunks.current, [11, 22, 33]);
    playing.cancel();
    playing.cancel();
    expect(await chunks.moveNext().timeout(const Duration(seconds: 3)), false);
    expect(playing.failure, isNull);
    await expectLater(playing.request(), throwsFormatException);
    final redirected = voice('retry');
    await expectLater((await redirected.request()).stream.toList(), throwsFormatException);
    expect(redirected.failure.toString(), isNot(contains('private')));
    expect(requests.map((r) => r.uri.path), ['/speech/cancel', '/speech/retry']);
    expect(requests.every((r) => r.body == 'text=private'), true);
  }));

  test('流式朗读取消不发起请求，拒绝非 HTTPS、空音频、网页和跨站跳转', () => connect(() async {
    OnlineSpeechStream create(String url) => OnlineSpeechStream({
      'name': '示例', 'url': url, 'contentType': 'audio/mpeg\r\nBad: 1',
    }, 'private', 10);
    final stopped = create('$_origin/speech/live')..cancel();
    await expectLater(stopped.request(), throwsFormatException);
    final paused = create('$_origin/speech/live');
    final pending = await paused.request();
    paused.cancel();
    expect(await pending.stream.toList(), isEmpty);
    for (final path in ['http://127.0.0.1:1', '$_origin/speech/empty', '$_origin/article', '$_origin/cross']) {
      final source = create('$path?q={{speakText}}');
      final audio = await source.request();
      expect(audio.contentType, 'audio/mpeg');
      await expectLater(audio.stream.toList(), throwsFormatException);
      expect(source.failure.toString(), isNot(contains('private')));
      await expectLater(source.request(), throwsFormatException);
    }
    expect(requests.map((r) => r.uri.path), ['/speech/empty', '/article', '/cross']);
  }));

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

  test('只开启发现的书源能缓存、试读和入架，搜索、换源与停用后的旧请求仍受限制', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{..._source, 'enabled': false, 'enabledExplore': true}]);
    final source = await db.source(false, _origin);
    final int revision = source['lastUpdateTime'];
    final rows = await onlineResults(source, '/explore', explore: true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final details = await onlineDetails(source, rows.single);
    final entries = await onlineDirectory(source, details);
    await db.cacheSearch(source, now, rows, explore: true);
    await expectLater(db.cacheSearch(source, now, rows), throwsFormatException);
    await expectLater(db.previewOnline({...details, 'fromExplore': false}, entries, revision), throwsFormatException);
    await db.previewOnline(details, entries, revision);
    final preview = (await db.book(details['bookUrl']))!;
    expect(preview.containsKey('fromExplore'), isFalse);
    await db.finishPreview(preview, false);
    await db.onlineBook(details, entries, revision);
    final book = (await db.book(details['bookUrl']))!;
    expect(book['name'], '雪月');
    expect((await db.directory(book['bookUrl'])), hasLength(entries.length));
    await db.importSources(false, true, [{..._source, 'enabledExplore': false}]);
    final updated = await db.source(false, _origin);
    final time = DateTime.now().millisecondsSinceEpoch;
    await expectLater(db.cacheSearch(source, time, rows, explore: true), throwsFormatException);
    await expectLater(db.cacheSearch(updated, time, rows, explore: true), throwsFormatException);
    await db.cacheSearch(updated, time, rows);
  }));

  test('发现复用搜索规则，重名地址先去重再反转，封面搜索仅处理首本有效书', () => connect(() async {
    final source = {
      ..._source, 'ruleExplore': {},
      'ruleSearch': {'bookList': '-li', 'name': 'a@text', 'author': 'b@text',
        'bookUrl': 'a@href', 'coverUrl': 'img@src', 'wordCount': 'i@text'},
    };
    expect(hasSearchCover(_source), isFalse);
    expect(hasSearchCover(source), isTrue);
    final list = await onlineResults(source, '/covers', explore: true);
    expect(list.map((book) => book['name']), ['月', '雪']);
    expect(list.first['coverUrl'], isEmpty);
    final book = (await onlineResults(source, '/covers', firstOnly: true)).single;
    expect(book['name'], '雪');
    expect(book['author'], '林');
    expect(book['coverUrl'], '$_origin/a.png');
    expect(book['wordCount'], '1.2万字');
  }));

  test('搜索直达详情和空列表回退均复用响应，改名需书源明确开启', () => connect(() async {
    final rules = {'init': 'main', 'name': 'h1@text', 'author': 'b@text', 'wordCount': 'i@text', 'tocUrl': 'a@href'};
    final source = {..._source, 'ruleSearch': {'bookList': 'li'}, 'ruleBookInfo': rules};
    for (final pattern in ['', r'.*/direct']) {
      final hits = await onlineResults({...source, 'bookUrlPattern': pattern}, '/direct');
      expect(hits.single['name'], '春');
      expect(hits.single['author'], '林');
      expect(hits.single['wordCount'], '10000字');
      expect(hits.single['bookUrl'], '$_origin/direct');
      expect(hits.single['tocUrl'], '$_origin/toc');
    }
    expect(requests, hasLength(2));
    expect(await onlineResults({...source, 'bookUrlPattern': r'.*/other'}, '/direct'), isEmpty);
    final old = {'bookUrl': '$_origin/direct', 'name': '原书', 'author': '旧作者'};
    final same = await onlineDetails(source, old);
    expect([same['name'], same['author']], ['原书', '旧作者']);
    final renamed = await onlineDetails({...source, 'ruleBookInfo': {...rules, 'canReName': '1'}}, old);
    expect([renamed['name'], renamed['author']], ['春', '林']);
  }));

  test('预览选择封面不改原图，入架后选择默认图保留进度并拒绝覆盖较新的选择', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.source(false, _origin);
    final hit = (await onlineResults(source, source['searchUrl'], key: '雪')).single;
    final details = await onlineDetails(source, hit);
    final selected = {...details, 'customCoverUrl': '$_origin/chosen.png'};
    await db.cacheCandidates(source, '雪', [{...hit, 'coverUrl': selected['customCoverUrl']}], coverOnly: true);
    expect((await db.candidates('雪')).single['coverUrl'], '$_origin/chosen.png');
    expect(await db.book(hit['bookUrl']), isNull);
    await db.previewOnline(selected, await onlineDirectory(source, details), source['lastUpdateTime']);
    final preview = (await db.book(hit['bookUrl']))!;
    expect(bookCoverPath(preview), '$_origin/chosen.png');
    await db.finishPreview(preview, true);
    await db.saveBookCover(preview, 'use_default_cover');
    await expectLater(db.saveBookCover(preview, '$_origin/stale.png'), throwsFormatException);
    final saved = (await db.book(hit['bookUrl']))!;
    expect(bookCoverPath(saved), 'use_default_cover');
    expect(saved['coverUrl'], '$_origin/cover.png');
    expect(saved['durChapterTitle'], preview['durChapterTitle']);
  }));

  test('脚本变量逐书隔离，详情可以沿用和移除，换源缓存不留私有值', () => connect(() async {
    final db = await _library();
    final configured = {
      ..._source,
      'ruleSearch': {
        'bookList': 'li',
        'name': 'a@text@js:book.putVariable("slug",java.getString("a@href")); result',
        'author': 'b@text@js:java.put("by", result); result',
        'intro': '作者：@get:{by}',
        'bookUrl': '@js:book.getVariable("slug")',
      },
      'ruleBookInfo': {
        'intro': '@js:const slug = java.get("slug"); book.putVariable("slug",null); slug',
        'author': '@get:{by}',
      },
    };
    await db.importSources(false, false, [configured]);
    final source = await db.source(false, _origin);
    final hits = await onlineResults(source, '/covers');
    expect(hits.map((r) => r['bookUrl']), ['$_origin/a', '$_origin/b']);
    expect(hits.first['intro'], '作者：作者：林 著');
    expect(hits.last['intro'], '作者：');
    expect(jsonDecode(hits.last['variable'])['slug'], '/b');
    final detail = await onlineDetails(source, {...hits.first, 'bookUrl': '$_origin/direct'});
    expect(detail['intro'], '/a');
    expect(jsonDecode(detail['variable']), isNot(contains('slug')));
    expect(jsonDecode(hits.first['variable'])['slug'], '/a');
    await db.cacheCandidates(source, hits.first['name'], [hits.first]);
    expect((await db.candidates(hits.first['name'])).single, isNot(contains('variable')));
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
      expect(requests.map((r) => r.method), ['GET', 'GET', 'MKCOL', 'PUT']);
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
      expect(await checkSavedBackups(0, enabled: false), isNull);
      expect(requests, isEmpty);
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

  test('批量换源跳过本地、同源和异类，失败后继续寻找同名作者并复核旧书', () => connect(() async {
    final db = await _library();
    final old = '$_origin/old';
    routes['/batch'] = jsonEncode({'hits': [
      {'url': '/foreign', 'title': '雪月', 'author': '其他作者'},
      {'url': '/book', 'title': '雪月', 'author': '林舟'},
    ]});
    await db.importSources(false, false, [
      {..._source, 'bookSourceUrl': old},
      {..._source, 'searchUrl': '/batch?q={{key}}'},
    ]);
    final source = await db.source(false, _origin);
    final book = {'bookUrl': old, 'origin': old, 'name': '雪月', 'author': '作者：林舟', 'tocUrl': '$_origin/novel/toc'};
    await db.onlineBook(book, [
      {'url': '$_origin/old/one', 'title': '甲', 'volume': false, 'vip': false, 'pay': false},
    ], (await db.source(false, old))['lastUpdateTime']);
    expect((await db.usedBookSources()).single['bookSourceUrl'], old);
    final saved = (await db.book(old))!;
    final task = BatchSourceChange();
    final progress = <int>[];
    await task.run(db, [
      {...saved, 'origin': 'loc_book'}, {...saved, 'origin': _origin},
      {...saved, 'type': 64}, {...saved, 'name': '不存在'}, saved,
    ], source, 0, progress: progress.add, apply: (previous, pick) async {
      await db.switchOnline(previous, pick.book, pick.chapters, pick.source['lastUpdateTime']);
      return true;
    });
    expect(progress, [1, 2, 3, 4, 5]);
    expect([task.changed, task.skipped, task.failed], [1, 3, 1]);
    expect(task.firstFailure, contains('不存在'));
    expect(await db.book(old), isNull);
    expect((await db.usedBookSources()).single['bookSourceUrl'], _origin);
    expect((await db.books()).single['author'], '林舟');
    expect(requests.map((r) => r.uri.path), ['/batch', '/batch', '/book', '/novel/index', '/novel/toc', '/novel/page2']);
  }));

  test('批量换源取消后不写入，不等待剩余换源间隔或发送后续请求', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.source(false, _origin);
    const book = {'bookUrl': 'old', 'name': '雪月', 'author': '1', 'type': 8, 'origin': 'site'};
    final task = BatchSourceChange();
    await task.run(db, [book, book], source, 9999, progress: (_) => task.stop(),
        apply: (_, _) async => fail('已取消')).timeout(const Duration(seconds: 2));
    expect(requests, isEmpty);
    final wait = BatchSourceChange();
    final positions = <int>[];
    await wait.run(db, [book, book], source, 9999, progress: positions.add, apply: (_, _) async {
      Future<void>.delayed(const Duration(milliseconds: 10), wait.stop);
      return false;
    }).timeout(const Duration(seconds: 5));
    expect(positions, [1]);
    expect(wait.stopped, true);
    expect(wait.skipped, 1);
    expect(requests.where((r) => r.uri.path == '/search'), hasLength(1));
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

  test('目录分页去重后按显示顺序执行 formatJs，gInt 连续，单章脚本错误保留原标题', () => connect(() async {
    final book = {'bookUrl': '$_origin/book', 'tocUrl': '$_origin/novel/toc'};
    Future<List> titles(String script, {bool reverse = false}) async {
      final rows = await onlineDirectory({
        ..._source, 'ruleToc': {..._source['ruleToc'] as Map, 'formatJs': script},
      }, {...book, 'readConfig': jsonEncode({'reverseToc': reverse})});
      return rows.map((row) => row['title']).toList();
    }
    const script = 'chapter.isVolume ? title : index + "-" + (++gInt) + ":" + title';
    expect(await titles(script), ['上卷', '2-1:甲', '3-2:乙']);
    expect(await titles(script, reverse: true), ['上卷', '2-2:甲', '1-1:乙']);
    expect(await titles('if (index == 2) throw Error(); chapter.tag || title'), ['上卷', '甲', '昨天']);
    expect(await titles('java.ajax("/script")'), ['上卷', '甲', '乙']);
    expect(requests.any((row) => row.uri.path == '/script'), isFalse);
    final source = {
      ..._source,
      'ruleToc': {
        ..._source['ruleToc'] as Map,
        'chapterName': 'text@js:chapter.putVariable("original",result); result',
        'formatJs': '''
          const name = chapter.getVariable("original");
          chapter.putVariable("order", index);
          chapter.putVariable("original", null);
          if (index === 2) throw Error();
          chapter.getVariable("order") + ":" + chapter.index + name''',
      },
    };
    final saved = await onlineDirectory(source, {...book, 'readConfig': '{"reverseToc":true}'});
    expect(saved.map((row) => row['index']), [2, 1, 0]);
    expect(saved.map((row) => row['title']), ['3:2上卷', '甲', '1:0乙']);
    expect(saved.map((row) => jsonDecode(row['variable'])), [{'order': '3'}, {'original': '甲'}, {'order': '1'}]);
    final preview = await onlineDirectory(source, {...book, 'reverseToc': true});
    expect(preview.map((row) => row['index']), [0, 1, 2]);
    expect(preview.map((row) => row['title']), ['1:0乙', '甲', '3:2上卷']);
    expect(preview.every((row) => row['bookUrl'] == book['bookUrl']), isTrue);
  }));

  test('更新前脚本刷新失效目录地址，只接受原书和同站脚本修改，失败保留原目录', () => connect(() async {
    final db = await _library();
    final book = {
      'bookUrl': '$_origin/book', 'tocUrl': '$_origin/expired',
      'name': '山海', 'author': '1', 'origin': _origin,
    };
    Map rule(String script) => {..._source, 'ruleToc': {..._source['ruleToc'] as Map, 'preUpdateJs': script}};
    await db.importSources(false, false, [rule('java.refreshTocUrl()')]);
    final source = await db.source(false, _origin);
    final String url = book['bookUrl']!;
    await db.onlineBook(book, [
      {'url': '$_origin/one', 'title': '甲', 'vip': false, 'pay': false, 'volume': false},
    ], source['lastUpdateTime']);
    await updateOnlineDirectory(db, (await db.book(url))!);
    expect((await db.book(url))!['tocUrl'], '$_origin/novel/toc');
    expect((await db.directory(url)).map((row) => row['title']), ['上卷', '甲', '乙']);
    expect((await prepareDirectory(rule('java.reGetBook()'), book))['tocUrl'], '$_origin/novel/toc');
    final replay = await prepareDirectory(rule('''
      const reply = java.ajax("/script");
      java.refreshTocUrl();
      if (!book.tocUrl.endsWith("/novel/toc") || reply !== "脚本回包") throw Error();
      book.tocUrl += "?next=1";
    '''), book);
    expect(replay['tocUrl'], '$_origin/novel/toc?next=1');
    expect(requests.where((request) => request.uri.path == '/script'), hasLength(1));
    await expectLater(prepareDirectory(rule('java.refreshTocUrl(); book.tocUrl = "https://other.invalid/"'), book),
        throwsFormatException);
    await expectLater(prepareDirectory(rule('for(let i=0;i<4;i++) java.refreshTocUrl()'), book), throwsFormatException);
    expect((await prepareDirectory(rule('book.tocUrl = "/toc"'), book))['tocUrl'], '$_origin/toc');
    await expectLater(prepareDirectory(rule('book.tocUrl = "https://other.invalid/"'), book), throwsFormatException);
    await expectLater(prepareDirectory(rule('java.reGetBook()'), {...book, 'bookUrl': '$_origin/old'}), throwsFormatException);
    await db.importSources(false, true, [rule('throw Error()')]);
    await expectLater(updateOnlineDirectory(db, (await db.book(url))!), throwsFormatException);
    expect((await db.directory(url)).map((row) => row['title']), ['上卷', '甲', '乙']);
    expect(requests.any((row) => row.uri.path == '/expired'), isFalse);
  }));

  test('详情脚本可设置新书倒序，格式化、试读入架和刷新方向相同，手动调整后保留选择', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source,
      'ruleBookInfo': {
        ..._source['ruleBookInfo'] as Map,
        'name': '@js:book.setReverseToc(true); book.name',
        'author': '@js:book.getReverseToc() ? "甲" : "乙"',
      },
      'ruleToc': {..._source['ruleToc'] as Map, 'formatJs': 'index + title'},
    }]);
    final source = await db.source(false, _origin);
    final url = '$_origin/book';
    final book = await onlineDetails(source, {'bookUrl': url, 'name': '雪', 'origin': _origin});
    expect(book['author'], '甲');
    final entries = await onlineDirectory(source, book);
    expect(entries.map((row) => row['title']), ['1乙', '2甲', '3上卷']);
    await db.previewOnline(book, entries, source['lastUpdateTime']);
    final preview = (await db.book(url))!;
    expect(jsonDecode(preview['readConfig'])['reverseToc'], true);
    await db.finishPreview(preview, true);
    await updateOnlineDirectory(db, (await db.book(url))!);
    expect((await db.directory(url)).map((row) => row['title']), ['1乙', '2甲', '3上卷']);
    await db.reverseToc((await db.book(url))!, 0, entries.first['url'], false);
    await updateOnlineDirectory(db, (await db.book(url))!);
    expect((await db.directory(url)).map((row) => row['title']), ['1上卷', '2甲', '3乙']);
  }));

  test('校验和调试会读取带正文链接的卷，单章回绕首章地址并阻止重复翻页', () => connect(() async {
    final source = {
      ..._source,
      'ruleToc': {'chapterList': 'li:has(a)', 'chapterName': 'text', 'chapterUrl': 'a@href', 'isVolume': 'text'},
      'ruleContent': {
        'content': 'p@text@js:if (!nextChapterUrl.endsWith("/two")) throw Error("缺少回绕地址"); result',
        'nextContentUrl': '@js:nextChapterUrl',
      },
    };
    const options = {'search': true, 'info': true, 'chapters': true, 'content': true};
    await checkSource(source, false, options, () => true);
    expect(requests.where((r) => r.uri.path == '/two'), hasLength(1));
    final logs = await debugSource(source, false, '++$_origin/novel/toc').toList();
    expect(requests.where((r) => r.uri.path == '/two'), hasLength(2));
    expect(logs.last, isNotEmpty);
  }));

  test('调试输出仅记录同站请求重放后的最终脚本日志', () => connect(() async {
    final logs = await debugSource({
      ..._source,
      'ruleContent': {'content': 'p@text@js:java.log("起始"); java.log(java.ajax("/script")); result'},
    }, false, '--$_origin/one').toList();
    expect(logs.where((line) => line == '起始'), hasLength(1));
    expect(logs.where((line) => line == '脚本回包'), hasLength(1));
    expect(logs.last, '广告起');
  }));

  test('书源调试只保留各阶段首个响应，详情重定向和多页解析不重复请求', () => connect(() async {
    final run = SourceDebugRun();
    final log = await debugSource(_source, false, '雪&月', run: run).toList();
    expect(log.last, '甲起\n甲终');
    expect(log.first, matches(RegExp(r'^\[\d\d:\d\d\.\d{3}\] 搜索 雪&月')));
    expect(run.pages.keys, [DebugPage.search, DebugPage.book, DebugPage.toc, DebugPage.content]);
    expect(run.pages[DebugPage.search], contains('"title":"雪&月"'));
    expect(run.pages[DebugPage.book], endsWith(routes['/novel/index']!));
    expect(run.pages[DebugPage.toc], endsWith(routes['/novel/toc']!));
    expect(run.pages[DebugPage.content], endsWith(routes['/one']!));
    expect(requests.map((r) => r.uri.path),
        ['/search', '/book', '/novel/index', '/novel/toc', '/novel/page2', '/one', '/part2']);
    run.cancel();
    expect(run.pages, isEmpty);
  }));

  test('搜索命中详情时共用源码，正文解析失败仍可查看原文，跳过脚本内部请求', () => connect(() async {
    final run = SourceDebugRun();
    final source = {
      ..._source,
      'searchUrl': '/novel/index',
      'bookUrlPattern': r'.*/novel/index',
      'ruleBookInfo': {'init': 'main', 'name': 'a@text', 'tocUrl': 'a@href'},
      'ruleContent': {'content': 'p@text@js:java.ajax("/script");throw Error("bad rule")'},
    };
    await expectLater(debugSource(source, false, '春', run: run).toList(), throwsFormatException);
    expect(run.pages[DebugPage.search], endsWith(routes['/novel/index']!));
    expect(run.pages[DebugPage.book], run.pages[DebugPage.search]);
    expect(run.pages[DebugPage.content], endsWith(routes['/one']!));
    expect(requests.map((r) => r.uri.path), ['/novel/index', '/novel/toc', '/novel/page2', '/one', '/script']);
  }));

  test('订阅调试仅在无摘要且有正文规则时加载首篇，两段原文分开保存', () => connect(() async {
    final source = {
      'sourceName': '订阅', 'sourceUrl': '$_origin/feed', 'sortUrl': '分类::/feed',
      'ruleArticles': 'li', 'ruleTitle': 'a@text', 'ruleLink': 'a@href', 'ruleContent': 'main@text',
    };
    final run = SourceDebugRun();
    expect(await debugSource(source, true, '', run: run).toList(), contains('新闻正文'));
    expect(run.pages[DebugPage.list], endsWith(routes['/feed']!));
    expect(run.pages[DebugPage.content], endsWith(routes['/article']!));
    for (final extra in [{'ruleDescription': 'em@text'}, {'ruleContent': ''}]) {
      final skipped = SourceDebugRun();
      await debugSource({...source, ...extra}, true, '', run: skipped).drain<void>();
      expect(skipped.pages.keys, [DebugPage.list]);
    }
    expect(requests.map((r) => r.uri.path), ['/feed', '/article', '/feed', '/feed']);
  }));

  test('正文源码限制 32K，取消能打断当前读取并清空响应', () => connect(() async {
    routes['/large'] = '<main>${'大' * 33000}</main>';
    final run = SourceDebugRun();
    await debugSource(_source, false, '--$_origin/large', run: run, raw: true).drain<void>();
    const suffix = '\n\n数据太大，无法全部显示…';
    expect(run.pages[DebugPage.content], endsWith(suffix));
    expect(run.pages[DebugPage.content]!.length, 32 * 1024 + suffix.length);
    final slow = SourceDebugRun();
    final pending = expectLater(debugSource(_source, false, '--$_origin/speech/cancel', run: slow).toList(),
        throwsA(isA<IOException>()));
    for (var i = 0; i < 200 && requests.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(requests.last.uri.path, '/speech/cancel');
    slow.cancel();
    await pending.timeout(const Duration(seconds: 3));
    expect(slow.pages, isEmpty);
  }));

  test('只恢复 Android 书架时，Web 首次取目录补载章节，再次读取复用本地目录', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.source(false, _origin);
    final url = '$_origin/restored-book';
    await db.onlineBook({
      'bookUrl': url, 'tocUrl': '$_origin/novel/toc', 'origin': _origin, 'name': '春雨', 'author': '水',
    }, [
      {'url': '$_origin/old', 'title': '旧章', 'vip': false, 'pay': false, 'volume': false},
    ], source['lastUpdateTime']);
    final archive = await db.backupAndroid({'xml': '<map/>'});
    final restored = await _library();
    final copy = await File('${restored.directoryPath}/backups/web/books.zip').create(recursive: true);
    await File(archive).copy(copy.path);
    await restored.restore(copy.path);
    expect(await restored.directory(url), isEmpty);
    final web = LibraryWeb(restored, Directory(restored.directoryPath));
    Future<List> catalog() async => await web.handle('/getChapterList', {'url': [url]}, '', null, () => true) as List;
    expect(await catalog(), hasLength(3));
    expect(requests.any((request) => request.uri.path == '/novel/toc'), isTrue);
    final count = requests.length;
    expect(await catalog(), hasLength(3));
    expect(requests, hasLength(count));
  }));

  test('网页刷新运行更新前脚本，断开时保留原目录，书籍和章节变量仅在本机存储', () => connect(() async {
    final db = await _library();
    final web = LibraryWeb(db, Directory.systemTemp);
    final url = '$_origin/book';
    final fields = {'url': [url]};
    await db.importSources(false, false, [{
      ..._source,
      'ruleToc': {
        ..._source['ruleToc'] as Map,
        'preUpdateJs': 'if (source.getVariable()) throw Error(); book.tocUrl = "/novel/toc"',
        'chapterName': 'text@js:chapter.putVariable("note", "private"); result',
      },
    }]);
    await db.saveVariable(_origin, '', 'app-only');
    await db.onlineBook({
      'bookUrl': url, 'tocUrl': '$_origin/expired', 'origin': _origin,
      'name': '春雨', 'author': '水', 'variable': '{"secret":"private"}',
    }, [
      {'url': '$_origin/one', 'title': '旧', 'vip': false, 'pay': false, 'volume': false},
    ], (await db.source(false, _origin))['lastUpdateTime']);
    await expectLater(web.handle('/refreshToc', fields, '', null, () => requests.isEmpty),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', '连接已断开')));
    expect((await db.directory(url)).single['title'], '旧');
    for (final path in ['/refreshToc', '/getChapterList', '/getBookshelf']) {
      final rows = await web.handle(path, fields, '', null, () => true) as List;
      expect(rows, hasLength(path == '/getBookshelf' ? 1 : 3));
      expect(rows.every((row) => !row.containsKey('variable')), true);
    }
    expect((await db.book(url))!['variable'], '{"secret":"private"}');
    expect((await db.directory(url)).first['variable'], '{"note":"private"}');
    expect(requests.any((request) => request.uri.path == '/expired'), false);
  }));

  test('目录脚本的 source.setVariable 只作用于当前请求，允许更新目录规则读取，不写用户变量', () => connect(() async {
    final db = await _library();
    final source = {
      ..._source,
      'ruleToc': {
        ..._source['ruleToc'] as Map,
        'preUpdateJs': '''
          if (source.getVariable() <= 0 || source.getVariable() === "NaN" || book.variable == null) {
            book.variable = "";
            source.setVariable(39);
          }
          book.putVariable("marker", "新");
        ''',
        'chapterName': 'text@js:source.getVariable() + book.getVariable("marker") + result',
      },
    };
    await db.importSources(false, false, [source]);
    await db.saveVariable(_origin, '', 'NaN');
    final book = {
      'bookUrl': '$_origin/book', 'tocUrl': '$_origin/novel/toc',
      'name': '山海', 'author': '1', 'origin': _origin,
    };
    final String url = book['bookUrl']!;
    await db.onlineBook(book, [
      {'url': '$_origin/one', 'title': '甲', 'vip': false, 'pay': false, 'volume': false},
    ], (await db.source(false, _origin))['lastUpdateTime']);
    await updateOnlineDirectory(db, (await db.book(url))!);
    expect((await db.directory(url)).map((row) => row['title']), ['39新上卷', '39新甲', '39新乙']);
    expect(await db.sourceVariable(_origin), 'NaN');
    expect((await db.book(url))!['variable'], isNull);
    await expectLater(prepareDirectory({
      ..._source, 'ruleToc': {'preUpdateJs': 'source.setVariable("书".repeat(24000))'},
    }, book), throwsFormatException);
  }));

  test('未入架试读可读正文，退出丢弃后可重试，保留后不可被旧退出动作删除', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source,
      'ruleToc': {..._source['ruleToc'] as Map, 'isVip': 'a@data-vip', 'isPay': 'a@data-pay'},
    }]);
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
    expect((toc.last['tag'], toc.last['isVip'], toc.last['isPay']), ('昨天', 1, 0));
    expect(await chapterText(db, trial, source, toc, 1), '甲起\n甲终');
    expect((await db.directory(url))[1]['wordCount'], '5字');
    db.preferences({'readingStyle': {'tocCountWords': false}});
    await db.cacheText(source, toc.last, const ChapterContent('文字'));
    expect((await db.directory(url)).last['wordCount'], isNull);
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

  test('清理自动预读不删除已选择离线下载的章节和原有缓存', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final book = {'bookUrl': '$_origin/book', 'tocUrl': '$_origin/novel/toc', 'origin': _origin, 'name': '山', 'author': '林'};
    final rows = [for (final name in ['one', 'two', 'part2']) {
      'url': '$_origin/$name', 'title': name, 'volume': false, 'vip': false, 'pay': false,
    }];
    await db.onlineBook(book, rows, source['lastUpdateTime']);
    final chapters = await db.directory(book['bookUrl']!);
    await db.cacheText(source, chapters[0], const ChapterContent('旧缓存'));
    await prefetchChapters(db, book, source, chapters, 0, 2, () => true);
    expect(await db.cachedPages(book['bookUrl']!), {0, 1, 2});
    await db.saveDownloadRange(book['bookUrl']!, chapters[1]['url'], chapters[1]['url']);
    await db.clearPrefetch();
    expect(await db.cachedPages(book['bookUrl']!), {0, 1});
    expect(await db.cachedText(chapters[0]), '旧缓存');
    expect(await db.cachedText(chapters[1]), isNotNull);
    expect(await db.cachedText(chapters[2]), isNull);
  }));

  test('校验失效分组、失败备注和响应时间随复查更新，保留用户备注与来源发布时间', () => connect(() async {
    final db = await _library();
    routes['/check-empty'] = '{"hits":[]}';
    await db.importSources(false, false, [{
      ..._source, 'searchUrl': '/check-empty?token=private', 'bookUrlPattern': 'NONE', 'lastUpdateTime': 42,
      'bookSourceGroup': '自用,校验超时', 'bookSourceComment': '// Error: 过期\n\n用户备注',
    }]);
    final run = SourceCheckRun();
    final base = await db.source(false, _origin);
    final steps = <String>[];
    final options = sourceChecks({'seconds': '60', 'info': false});
    final checked = (await run.check(db, base, false, options, steps.add))!;
    expect(steps.map((s) => s.split(' ').last), ['开始校验', '校验搜索', '校验发现']);
    expect(requests.map((r) => r.uri.path), ['/check-empty', '/explore']);
    expect(checked.invalid, isTrue);
    expect(checked.message, matches(RegExp(r'^\[\d\d:\d\d\.\d\d\d\] 校验失败:搜索失效$')));
    expect(checked.row['bookSourceGroup'], '自用,搜索失效');
    expect(checked.row['bookSourceComment'], '// Error: 搜索失效\n\n用户备注');
    expect(checked.row['respondTime'], greaterThanOrEqualTo(60000));
    expect(checked.row['lastUpdateTime'], base['lastUpdateTime']);
    expect(await db.source(false, _origin), checked.row);
    await expectLater(run.check(db, base, false, options, steps.add), throwsFormatException);
    expect(requests, hasLength(2));
    routes['/check-empty'] = '{"hits":[{"title":"恢复","url":"/book","author":"林"}]}';
    final recheck = (await run.check(db, checked.row, false, options, steps.add))!;
    expect(recheck.invalid, isFalse);
    expect(recheck.message, endsWith('校验成功'));
    expect(recheck.row['bookSourceGroup'], '自用');
    expect(recheck.row['bookSourceComment'], '用户备注');
    expect(recheck.row['respondTime'], lessThan(60000));
    expect(await db.importVersions('bookSource', [recheck.row]), [42]);
  }));

  test('缺少搜索和发现链接不发请求，目录、正文为空分别记录对应阶段', () => connect(() async {
    final options = sourceChecks(null);
    expect(await checkSource({..._source, 'searchUrl': ' ', 'exploreUrl': '分类'}, false, options, () => true),
        ['搜索链接规则为空', '发现规则为空']);
    expect(requests, isEmpty);
    expect(await checkSource({..._source, 'ruleToc': {'chapterList': 'missing'}}, false, options, () => true),
        ['搜索目录失效', '发现目录失效']);
    expect(await checkSource({..._source, 'ruleContent': {'content': 'missing@text'}}, false, options, () => true),
        ['搜索正文失效', '发现正文失效']);
  }));

  test('通知取消校验立即断开 HTTPS，保留已完成结果，待校验书源没有发出请求或写入', () => connect(() async {
    final db = await _library();
    db.threadCount = 1;
    db.checkOptions = sourceChecks({'seconds': '60', 'discover': false, 'info': false});
    final urls = ['$_origin/saved', _origin, '$_origin/waiting'];
    await db.importSources(false, false, [
      {..._source, 'bookSourceUrl': urls.first, 'searchUrl': ''},
      {..._source, 'searchUrl': '/speech/cancel?secret=hidden'},
      {..._source, 'bookSourceUrl': urls.last},
    ]);
    final rows = [for (final url in urls) await db.source(false, url)];
    final tasks = Transfers((_, _) async {});
    final batch = SourceCheckBatch(db, transfers: tasks);
    addTearDown(batch.cancel);
    final pending = batch.start(rows);
    for (var i = 0; i < 400 && requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(requests.single.uri.path, '/speech/cancel');
    tasks.dispatch(tasks.serviceState['action']!, cancel: true);
    await pending.timeout(const Duration(seconds: 3));
    expect(requests, hasLength(1));
    expect((await db.source(false, urls.first))['bookSourceGroup'], '搜索链接规则为空');
    for (final row in rows.skip(1)) {
      expect(batch.message(row), '校验已取消');
      expect(await db.source(false, row['bookSourceUrl']), row);
    }
    expect(tasks.serviceState['locks'], 'none');
  }));

  test('停止校验关闭未完成的请求且不写入，超时仅影响对应书源', () => connect(() async {
    final db = await _library();
    final other = '$_origin/other';
    await db.importSources(false, false, [
      {..._source, 'searchUrl': '/speech/cancel?secret=hidden'},
      {..._source, 'bookSourceUrl': other},
    ]);
    final slow = await db.source(false, _origin), fast = await db.source(false, other);
    final run = SourceCheckRun();
    final options = sourceChecks({'seconds': '60', 'discover': false, 'info': false});
    final pending = run.check(db, slow, false, options, (_) {});
    for (var i = 0; i < 200 && requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(requests.single.uri.path, '/speech/cancel');
    run.cancel();
    expect(await pending.timeout(const Duration(seconds: 3)), isNull);
    expect(await run.check(db, fast, false, options, (_) {}), isNull);
    expect(requests, hasLength(1));
    expect(await db.source(false, _origin), slow);
    final retry = SourceCheckRun();
    final both = await Future.wait([
      retry.check(db, slow, false, {...options, 'seconds': '1'}, (_) {}),
      retry.check(db, fast, false, options, (_) {}),
    ]).timeout(const Duration(seconds: 6));
    expect(both.first!.row['bookSourceGroup'], '校验超时');
    expect(both.first!.row['bookSourceComment'], '// Error: 校验超时');
    expect(both.first!.row['respondTime'], greaterThanOrEqualTo(1900));
    expect(both.first!.invalid, isFalse);
    expect(both.last!.message, endsWith('校验成功'));
    expect(both.last!.row['bookSourceComment'], isNull);
  }));

  test('书源校验独立检查搜索与发现，按需校验详情，书源内的关键词优先', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    db.preferences({'checkSource': {'seconds': '900', 'chapters': false}});
    expect(db.checkOptions['seconds'], '900');
    await checkSource(source, false, {...db.checkOptions, 'keyword': '自定义'}, () => true);
    expect(requests.first.uri.queryParameters['q'], '雪&月');
    expect(requests.where((row) => row.uri.path == '/novel/index'), hasLength(2));
    expect(requests.map((row) => row.uri.path), isNot(contains('/novel/toc')));
    requests.clear();
    final onlySearch = {
      ...source, 'exploreUrl': null, 'ruleSearch': {..._source['ruleSearch'] as Map, 'checkKeyWord': ''},
    };
    await checkSource(onlySearch, false, {...db.checkOptions, 'keyword': '自定义', 'info': false}, () => true);
    expect(requests.single.uri.queryParameters['q'], '自定义');
    requests.clear();
    await checkSource(source, false, db.checkOptions, () => false);
    expect(requests, isEmpty);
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

  test('HTTPS 同站跳转沿用响应更新，脚本、调试、未启用和未登录来源均不读写会话', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [_source]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final origin = loginOrigin(source);
    await sourceDocument('/cookie/rotate', source: source);
    expect(await sourceCookie(source, origin), isNull);
    await saveSession(source, 'sid=first');
    await sourceDocument('/cookie/rotate', source: {...source, 'enabledCookieJar': false});
    await sourceDocument('/cookie/rotate', source: {...source, 'lastUpdateTime': -1});
    await evaluateSource(source, (input) => sourceUrlRule("@js:java.ajax('/cookie/rotate')", input, '', 1));
    final passive = await db.runtimeSource(source, session: false);
    expect(passive[#session], isNull);
    expect(source[#session], isTrue);
    await debugSource(passive, false, '--$_origin/cookie/rotate', raw: true).drain<void>();
    expect(requests.every((r) => r.cookie == null), isTrue);
    expect(await sourceCookie(source, origin), 'sid=first');
    requests.clear();
    await sourceDocument('/cookie/rotate', source: source);
    await sourceDocument('/script', source: source);
    await sourceDocument('/cookie/remove', source: source);
    await sourceDocument('/script', source: source);
    expect(requests.map((r) => r.cookie),
        ['sid=first', 'visit=once; sid=renewed', 'sid=renewed', 'visit=once; sid=renewed', null]);
    expect(await sourceCookie(source, origin), isNull);
  }));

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

  test('目录每章变量独立，正文标题和变量随翻页、全文替换、章节缓存及书签同步', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source,
      'ruleToc': {
        ..._source['ruleToc'] as Map,
        'chapterName': '''text@js:
          if (chapter.getVariable("name") || chapter.title || chapter.baseUrl !== baseUrl) throw Error();
          chapter.putVariable("name", result);
          java.put("shared", "");
          result''',
        'chapterUrl': 'a@href@js:if (chapter.title !== java.get("name")) throw Error(); result',
        'updateTime': '@get:{name}/@get:{shared}/@get:{title}',
        'isVip': '@js:chapter.tag.startsWith("乙") && !chapter.isVolume',
        'isPay': '@js:chapter.isVip && chapter.url.endsWith("/two")',
      },
      'ruleContent': {
        'title': 'p@text@js:chapter.getVariable("name") + result.slice(-1) + java.ajax("/script")',
        'content': '''p@text@js:
          if (chapter.isVip || chapter.index !== 1 || java.get("shared") !== "书") throw Error();
          const page = Number(chapter.getVariable("page")) + 1;
          chapter.putVariable("page", page);
          if (page === 1) book.putVariable("new", "全书");
          [title, java.get("page"), book.getVariable("new"), result].join("/")''',
        'nextContentUrl': '.next@href',
        'replaceRegex': '@js:chapter.putVariable("name", null); result.replace("广告", java.get("page"))',
      },
    }]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final url = '$_origin/book';
    final book = {
      'bookUrl': url, 'tocUrl': '$_origin/novel/toc', 'origin': _origin,
      'name': '冬雪', 'author': '林', 'variable': '{"shared":"书"}',
    };
    final entries = await onlineDirectory(source, book);
    expect(entries.map((e) => e['tag']), ['上卷/书/上卷', '甲/书/甲', '乙/书/乙']);
    expect(entries.last['vip'], isTrue);
    expect(entries.last['pay'], isTrue);
    await db.onlineBook(book, entries, source['lastUpdateTime']);
    final saved = (await db.book(url))!, rows = await db.readingDirectory(saved);
    expect(rows[1]['baseUrl'], '$_origin/novel/page2');
    expect(jsonDecode(rows.last['variable']), {'name': '乙', 'shared': ''});
    await db.bookmark(rows[1], 2, '摘录', '笔记');
    await chapterSource(db, saved, source, rows, 1, prefetch: true);
    expect(await db.cachedText(rows[1]), isNull);
    expect((await db.book(url))!['variable'], book['variable']);
    expect(rows[1]['title'], '甲');
    final page = await chapterSource(db, saved, source, rows, 1);
    expect(page.text, '甲起脚本回包/1/全书/2起\n甲起脚本回包/2/全书/终');
    expect((rows[1]['title'], rows[1]['rawTitle']), ('甲起脚本回包', '甲起脚本回包'));
    expect((await db.marks(saved)).single['chapterName'], '甲起脚本回包');
    expect(jsonDecode(rows[1]['variable']), {'shared': '', 'page': '2'});
    expect(jsonDecode(saved['variable']), {'shared': '书', 'new': '全书'});
    final reopened = (await db.book(url))!;
    expect(reopened['variable'], saved['variable']);
    final updated = (await db.directory(url))[1];
    expect(updated['title'], rows[1]['rawTitle']);
    expect(updated['variable'], rows[1]['variable']);
    expect(updated['wordCount'], '${page.text.length}字');
    expect(await db.cachedText(updated), page.text);
    await expectLater(db.cacheText(source, updated, page, refresh: ChapterRefresh.all), throwsFormatException);
    expect(await db.cachedText(updated), page.text);
    expect(requests.any((r) => r.uri.path == '/two'), isFalse);
  }));

  test('单独改名后刷新目录和正文保留用户标题，章节变量可更新，恢复原名后可重新接收来源标题', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source,
      'ruleContent': {
        'title': '@js:chapter.putVariable("token", "fresh"); "来源标题"',
        'content': 'p@text',
      },
    }]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final book = {'bookUrl': '$_origin/book', 'tocUrl': '$_origin/novel/toc', 'origin': _origin,
      'name': '手动改名', 'author': '林'};
    final url = book['bookUrl']!;
    await db.onlineBook(book, await onlineDirectory(source, book), source['lastUpdateTime']);
    final saved = (await db.book(url))!;
    final row = (await db.directory(url))[1];
    await db.bookmark(row, 1, '摘录', '书签');
    await db.editChapter(row, null, '自定标题', null);
    expect(await db.hasChapterEdits(url), isTrue);
    await updateOnlineDirectory(db, saved);
    final refreshed = (await db.book(url))!;
    final rows = await db.readingDirectory(refreshed);
    expect(rows[1]['title'], '自定标题');
    await chapterSource(db, refreshed, source, rows, 1, refresh: ChapterRefresh.current);
    expect(rows[1]['title'], '自定标题');
    expect(jsonDecode(rows[1]['variable']), {'token': 'fresh'});
    expect((await db.marks(refreshed)).single['chapterName'], '自定标题');
    await db.editChapter(rows[1], null, '甲', null);
    expect(await db.hasChapterEdits(url), isFalse);
    final restored = await db.readingDirectory(refreshed);
    await chapterSource(db, refreshed, source, restored, 1, refresh: ChapterRefresh.current);
    expect(restored[1]['title'], '来源标题');
    expect((await db.marks(refreshed)).single['chapterName'], '来源标题');
  }));

  test('虚拟分卷显示附注，真实分卷可读，末章不串首章，空分页和可选标题失败均容错', () => connect(() async {
    final chapter = {'url': '$_origin/one', 'title': '原名', 'isVolume': 1, 'tag': '卷首语'};
    expect(await onlineChapter(_source, {...chapter, 'url': '$_origin/toc#volume-2'}, null), '卷首语');
    expect(await onlineChapter({'ruleContent': {}}, chapter, null), chapter['url']);
    expect(requests, isEmpty);
    final source = {
      ..._source, 'ruleContent': {
        'title': '@put:{"partial":"p@text"}@js:throw Error()',
        'content': 'p@text@js:if (java.get("partial")) throw Error(); result.endsWith("起") ? "" : title + result',
        'nextContentUrl': '.next@href',
      },
    };
    expect(await onlineChapter(source, chapter, '$_origin/two'), '\n原名终');
    expect(requests.map((r) => r.uri.path), ['/one', '/part2']);
    requests.clear();
    final legacy = {'baseUrl': '$_origin/novel/page2', 'url': '../one, {"method":"POST"}', 'title': '甲'};
    expect(await onlineChapter(_source, legacy, 'two'), '甲起\n甲终');
    expect(requests.map((r) => (r.uri.path, r.method)), [('/one', 'GET'), ('/part2', 'GET')]);
    expect(await onlineChapter(_source, {'url': '$_origin/two', 'title': '单章'}, '$_origin/two'), '单章禁止串章');
  }));

  test('正文分段兼容块标签和实体，忽略隐藏脚本并按页补齐延迟加载的图片地址', () => connect(() async {
    final source = {
      ..._source,
      'ruleContent': {
        'content': """@js:'<article>甲&amp;乙<!--注--><hr><i>丙</i>&#128512;'
            + '<img data-original="a.jpg?x=1&amp;y=2"><style>隐藏</style></article>&lt;图&gt;'""",
      },
    };
    final page = await onlineChapterPage(source, {'url': '$_origin/novel/index'}, null);
    expect(page.text, '甲&乙\n丙😀\n<图>');
    expect(page.images, ['$_origin/novel/a.jpg?x=1&y=2']);
    expect(page.anchors, [7]);
  }));

  test('在线简介清理转义空格，保留引号内的示例和链接参数', () => connect(() async {
    for (final intro in ['&nbsp;&nbsp;雪&amp;amp;nbsp;山“&nbsp;”',
        '<p>&amp;nbsp;雪&amp;nbsp;山“&amp;nbsp;”</p>']) {
      final source = {
        ..._source, 'ruleBookInfo': {
          'intro': '@js:${jsonEncode(intro)}',
          'coverUrl': '@js:"/cover?x=1&amp;nbsp;y=2"',
        },
      };
      final details = await onlineDetails(source, {'bookUrl': '$_origin/novel/index', 'name': '山'});
      expect(details['intro'], '雪 山“&nbsp;”');
      expect(details['coverUrl'], '$_origin/cover?x=1&amp;nbsp;y=2');
    }
  }));

  test('正文清理重复转义的段首空格，保留插图、示例文字和全文替换后的 UTF-16 位置', () => connect(() async {
    const escaped = '&amp;nbsp;';
    final html = '<article>上段<br><br>${escaped * 8}有一门手艺😀'
        '<img src="a.jpg?x=1&amp;y=2"><br>&amp;#160;&amp;#xA0;下段&lt;b&gt;</article>';
    Future<ChapterContent> read(Map rule) => onlineChapterPage({
      ..._source, 'ruleContent': {'content': '@js:${jsonEncode(html)}', ...rule},
    }, {'url': '$_origin/novel/index'}, null);
    final page = await read({});
    expect(page.text, '上段\n 有一门手艺😀\n 下段<b>');
    expect(page.anchors, ['上段\n 有一门手艺😀'.length]);
    expect(page.images, ['$_origin/novel/a.jpg?x=1&y=2']);
    final replaced = await read({'replaceRegex': '##有一门##&nbsp;&nbsp;一门'});
    expect(replaced.text, '上段\n 一门手艺😀\n下段<b>');
    expect(replaced.anchors, ['上段\n 一门手艺😀'.length]);
    expect(replaced.images, page.images);
  }));

  test('正文规则可选择移除插图，保留原文对象替换字符和其余 UTF-16 锚点', () => connect(() async {
    final source = {
      ..._source, 'ruleContent': {
        'content': 'main@html@js:"\\ufffc" + result',
        'nextContentUrl': 'a@href',
        'replaceRegex': r'##<img src="[^"]+\.png">河##河',
      },
    };
    final page = await onlineChapterPage(source, {'url': '$_origin/art'}, null);
    expect(page.text, '\ufffc广告山😀河舟\n\ufffc雪夜');
    expect(page.images, ['$_origin/i/winter.png', '$_origin/i/winter.png']);
    expect(page.anchors, [11, 11]);
  }));

  test('有声书目录只记录有效的已解析章节，不记录直连、失效结果或签名链接', () => connect(() async {
    final db = await _library();
    final resolved = <String>{};
    final chapter = {'url': '$_origin/audio-content', 'title': '第一回'};
    Future<List<String>> read(String rule, {bool live = true}) => chapterMedia(
      db, {'origin': _origin}, {..._source, 'ruleContent': {'content': rule}}, chapter,
      audio: true, live: () => live, resolvedMedia: resolved,
    );
    expect(await read(''), [chapter['url']]);
    expect(resolved, isEmpty);
    await expectLater(read('missing@src'), throwsFormatException);
    expect(resolved, isEmpty);
    final tracks = ['$_origin/track.mp3?ticket=temporary'];
    expect(await read('audio@src', live: false), tracks);
    expect(resolved, isEmpty);
    expect(await read('audio@src'), tracks);
    expect(resolved, {chapter['url']});
  }));

  test('漫画真实分卷加载多页，正文规则改标题并过滤插图，预载和过期结果不改书籍变量', () => connect(() async {
    final db = await _library();
    await db.importSources(false, false, [{
      ..._source, 'bookSourceType': 2,
      'ruleContent': {
        'title': '@js:chapter.isVolume ? "卷头" : "正文"',
        'content': '''main@html@js:
          if (title !== "卷头") throw Error();
          java.put("page", Number(java.get("page")) + 1);
          book.putVariable("media", "当前卷");
          result''',
        'nextContentUrl': 'a@href',
        'replaceRegex': r'##<img src="[^"]+/i/b">##',
      },
    }]);
    final source = await db.runtimeSource(await db.source(false, _origin));
    final url = '$_origin/album';
    await db.onlineBook({
      'bookUrl': url, 'tocUrl': '$_origin/toc', 'origin': _origin, 'name': '画册', 'author': '林',
    }, [
      {'title': '分卷', 'url': '$_origin/images', 'volume': true, 'vip': false, 'pay': false},
    ], source['lastUpdateTime']);
    final book = (await db.book(url))!;
    final row = (await db.directory(url)).single;
    final stale = {...row};
    final resolved = <String>{};
    Future<List<String>> read(Map entry, {bool background = false, bool live = true}) =>
        chapterMedia(db, book, source, entry, audio: false, nextChapter: entry['url'],
            background: background, live: () => live, resolvedMedia: resolved);
    expect(await read(row, live: false), ['$_origin/a', '$_origin/i/c']);
    expect(resolved, isEmpty);
    expect((await db.directory(url)).single['title'], '分卷');
    expect(await read(row, background: true), ['$_origin/a', '$_origin/i/c']);
    expect(resolved, {row['url']});
    expect(row['title'], '卷头');
    expect(jsonDecode(row['variable']), {'page': '3'});
    expect((await db.book(url))!['variable'], isNull);
    resolved.clear();
    await expectLater(read(stale), throwsFormatException);
    expect(resolved, isEmpty);
    expect((await db.book(url))!['variable'], isNull);
    expect(await read(row), ['$_origin/a', '$_origin/i/c']);
    expect(resolved, {row['url']});
    expect(jsonDecode((await db.book(url))!['variable']), {'media': '当前卷'});
    expect(jsonDecode((await db.directory(url)).single['variable']), {'page': '6'});
    expect(await db.cachedPages(url), isEmpty);
    expect(await db.mediaList(url), isEmpty);
  }));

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
    expect((await db.directory(url))[1]['wordCount'], '2字');
    expect((await chapterSource(db, saved, null, rows, 1)).images, isEmpty);
    await db.editChapter(rows[1], '改写', rows[1]['title'], null);
    expect((await db.directory(url))[1]['wordCount'], '${page.text.length}字');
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

  test('动态订阅分类按来源版本与变量缓存，手动刷新重算，跳转判断不能发起请求', () => connect(() async {
    final source = {
      'sourceUrl': _origin, 'lastUpdateTime': 1, #variable: '甲',
      'sortUrl': '@js:java.ajax("/script") + source.getVariable() + "::/feed"',
      'shouldOverrideUrlLoading': 'url.endsWith("/blocked") && source.getVariable() === "甲"',
    };
    final cache = RssCategoriesCache();
    expect(await cache.load(source), {'脚本回包甲': '/feed'});
    expect(await cache.load(source), {'脚本回包甲': '/feed'});
    expect(requests, hasLength(1));
    await cache.load(source, refresh: true);
    expect(requests, hasLength(2));
    expect(await cache.load({...source, #variable: '乙'}), {'脚本回包乙': '/feed'});
    await cache.load({...source, #variable: '乙', 'lastUpdateTime': 2});
    expect(requests, hasLength(4));
    final link = Uri.parse('$_origin/blocked');
    expect(await rssBlocksNavigation(source, link), isTrue);
    expect(await rssBlocksNavigation(source, Uri.parse('$_origin/allowed')), isFalse);
    expect(await rssBlocksNavigation({...source, 'shouldOverrideUrlLoading': 'java.ajax("/script")'}, link), isFalse);
    expect(requests, hasLength(4));
  }));

  test('视频订阅样例可导入，空房间名仍可直达播放器', () => connect(() async {
    final db = await _library();
    final sources = (jsonDecode(await File('docs/rss-video.json').readAsString()) as List).cast<Map>();
    await db.importSources(true, false, sources);
    for (final item in sources) {
      final source = await db.runtimeSource(await db.source(true, item['sourceUrl']));
      expect(source['enableJs'], anyOf(true, 1));
      final categories = rssCategories(source);
      if (singleRss(source)) {
        expect(categories.values.single, item['sourceUrl']);
        continue;
      }
      routes['/cache.php'] = '{"data":{"datas":[{"roomName":"","introduction":"公开直播","profileRoom":"123"}]}}';
      addTearDown(() => routes.remove('/cache.php'));
      final url = categories['英雄联盟']!.replaceFirst('https://www.huya.com', _origin);
      final page = await subscriptionPage(source, '英雄联盟', url);
      expect(page.items.single['title'], '公开直播');
      expect(page.items.single['link'], 'https://liveshare.huya.com/iframe/123');
      expect(articleBody(page.items.single), isEmpty);
      expect(requests.single.uri.queryParameters['page'], '1');
      await subscriptionPage(source, '英雄联盟', page.next!, previous: [page.url]);
      expect(requests.last.uri.queryParameters['page'], '2');
    }
  }));

  test('公开短片样例通过订阅导入和数据库回读后只需一次列表请求', () => connect(() async {
    final db = await _library();
    final sources = (jsonDecode(await File('docs/video-source.json').readAsString()) as List).cast<Map>();
    await db.importSources(true, false, sources);
    final source = await db.runtimeSource(await db.source(true, sources.single['sourceUrl']));
    expect(videoRule(source), '');
    routes['/video-catalog.json'] = await File('docs/video-catalog.json').readAsString();
    addTearDown(() => routes.remove('/video-catalog.json'));
    final rows = await subscribe(source, '', '$_origin/video-catalog.json');
    expect(rows.map((row) => row['title']), ['花开', 'Sintel 预告片']);
    for (final row in rows) {
      expect(row['description'], isNotEmpty);
      expect(await articleText(source, row), endsWith('.mp4'));
    }
    expect(requests, hasLength(1));
  }));

  test('趣读视频源保留简介，详情页只解析播放地址，直链不预取视频', () => connect(() async {
    final db = await _library();
    final feed = '$_origin/videos';
    routes['/videos'] = '{"items":[{"title":"花开","link":"/v/page","about":"春天"}]}';
    routes['/v/page'] = '<video src="../spring.mp4?a=1&amp;b=2"></video>';
    addTearDown(() {
      routes.remove('/videos');
      routes.remove('/v/page');
    });
    await db.importSources(true, false, [{
      'sourceUrl': feed, 'sourceName': '短片', 'ruleArticles': r'$.items', 'ruleTitle': r'$.title',
      'ruleLink': r'$.link', 'ruleDescription': r'$.about', 'ruleContent': '@video:video@src',
    }]);
    final source = await db.runtimeSource(await db.source(true, feed));
    final row = (await subscribe(source, '', feed)).single;
    expect(row['description'], '春天');
    expect(videoRule(source), 'video@src');
    expect(await articleText(source, row), '$_origin/spring.mp4?a=1&b=2');
    expect(await articleText({...source, 'ruleContent': '@video:'}, row), '$_origin/v/page');
    expect(requests.map((r) => r.uri.path), ['/videos', '/v/page']);
    routes['/v/page'] = '<video src="file:///private"></video>';
    await expectLater(articleText(source, row), throwsFormatException);
    expect(directVideo(Uri.parse('https://cdn.invalid/v.M3U8?t=9')), isTrue);
  }));

  test('RSS 视频附件相对订阅地址解析，保留正文并随收藏离线重开', () => connect(() async {
    final db = await _library();
    final feed = '$_origin/news/rss';
    routes['/news/rss'] = '<rss><channel><item><title>片段</title><link>/articles/1</link>'
        '<description>预告</description><enclosure type="video/mp4" url="movie.mp4?a=1&amp;b=2"/></item>'
        '<item><title>无效</title><link>/articles/2</link><description>保留</description>'
        '<enclosure type="video/mp4" url="file:///private"/></item>'
        '<item><title>内嵌</title><link>/articles/3</link><description><![CDATA[<video src="/first"></video>]]></description>'
        '<enclosure type="video/mp4" url="other.mp4"/></item></channel></rss>';
    addTearDown(() => routes.remove('/news/rss'));
    await db.importSources(true, false, [{'sourceName': '本地视频', 'sourceUrl': feed}]);
    final source = await db.runtimeSource(await db.source(true, feed));
    final rows = await subscribe(source, '', feed);
    expect(rows, hasLength(3));
    expect(articleBody(rows[1]), '保留');
    expect(articleBody(rows[2]), '<video src="/first"></video>');
    await db.saveArticles(source, '', rows);
    final link = '$_origin/articles/1';
    await db.starArticle(feed, link);
    final saved = await db.favorite(feed, link);
    expect(saved!['description'], '预告');
    expect(articleBody(saved), contains('$_origin/news/movie.mp4?a=1&amp;b=2'));
    expect(articleBody(saved), contains('预告'));
    expect(requests.map((r) => r.uri.path), ['/news/rss']);
  }));

  test('订阅页面和图片逐次校验重定向目标，过滤来源凭据并保留自定义用户代理', () => connect(() async {
    final source = {
      'sourceUrl': _origin, 'enabledCookieJar': 1, 'lastUpdateTime': 12, #session: true,
      'header': '{"user-agent":"LocalReader/5.0","Cookie":"forged=1","Authorization":"forged"}',
      'contentWhitelist': '$_origin/book, $_origin/page.png',
    };
    await saveSession(source, 'login=fixture');
    final safe = rssWebSource(source);
    expect(safe[#session], isNull);
    expect(safe['header'], {'User-Agent': 'LocalReader/5.0'});
    await expectLater(rssWebDocument(Uri.parse('$_origin/book'), safe), throwsFormatException);
    expect(requests.single.uri.path, '/book');
    expect(requests.single.cookie, isNull);
    expect(requests.single.authorization, isNull);
    expect(agents.single, 'LocalReader/5.0');
    await expectLater(sourceImage('$_origin/book', safe), throwsFormatException);
    await expectLater(sourceImage('$_origin/novel/index', safe), throwsFormatException);
    expect(requests.map((r) => r.uri.path), ['/book', '/book']);
    expect(await sourceImage('$_origin/page.png', safe), isNotEmpty);
    final deny = rssWebSource({...source, 'contentBlacklist': '$_origin/ads'});
    expect((await rssWebDocument(Uri.parse('$_origin/book'), deny)).base.path, '/novel/index');
    expect(requests.last.cookie, isNull);
    expect(rssResourceAllowed(deny, Uri.parse('https://user@reader.invalid/img')), isFalse);
    expect(rssResourceAllowed(deny, Uri.parse('file:///private')), isFalse);
  }));

  test('分类和单页订阅按配置校验，文章变量与封面按行隔离', () => connect(() async {
    final db = await _library();
    final feed = '$_origin/start-rss';
    routes['/rss-vars'] = '<li><a href="/article" data-tag="A">甲</a><img src="file:///private"></li>'
        '<li><a href="/second" data-tag="B">乙</a><img src="/b.png"><img src="/hidden.png"></li>'
        '<li><a href="javascript:alert(1)">错误链接</a></li><b data-page="1" href="file:///unsafe"></b>';
    addTearDown(() => routes.remove('/rss-vars'));
    await db.importSources(true, false, [{
      'sourceName': '变量订阅', 'sourceUrl': feed, 'sourceGroup': '来源分组',
      'sortUrl': '分类::/rss-vars', 'ruleArticles': '-li',
      'ruleTitle': '@put:{"tag":"a@data-tag"}a@text', 'rulePubDate': '@get:{tag}',
      'ruleLink': 'a@href', 'ruleImage': 'img@src', 'ruleNextPage': '@put:{"page":"b@data-page"}b@href',
      'ruleContent': 'main@text@js:rssArticle.putVariable("saved","yes"); rssArticle.getVariable("tag") + java.get("tag") + result',
    }]);
    final source = await db.runtimeSource(await db.source(true, feed));
    await checkSource(source, true, {}, () => true);
    expect(requests.last.uri.path, '/rss-vars');
    final page = await subscriptionPage(source, '分类', '/rss-vars');
    expect(page.next, isNull);
    expect(page.items.map((e) => e['title']), ['乙', '甲']);
    expect(page.items.map((e) => e['pubDate']), ['B', 'A']);
    expect(page.items.map((e) => e['image']), ['$_origin/b.png', null]);
    expect(page.items.last['group'], '默认分组');
    expect(jsonDecode(page.items.last['variable']), {'page': '1', 'tag': 'A'});
    await db.saveArticles(source, '分类', page.items);
    final String link = page.items.last['link'];
    final article = (await db.article(feed, link))!;
    final result = await articlePage(source, article);
    expect(result.content, 'AA新闻正文');
    expect(jsonDecode(result.variable!), {'page': '1', 'tag': 'A', 'saved': 'yes'});
    await db.starArticle(feed, link);
    await db.articleContent(source, link, result.content, variable: result.variable);
    expect((await db.favorite(feed, link))!['variable'], result.variable);
    final single = {...source, 'singleUrl': 1, 'sortUrl': '@js:"打开::/article"', 'ruleContent': 'main@text'};
    await checkSource(single, true, {}, () => true);
    expect(requests.last.uri.path, '/article');
    expect((await debugSource(single, true, '').toList()).last, '新闻正文');
    expect((await debugSource(single, true, '', raw: true).toList()).last, '<main>新闻正文</main>');
    final post = {...single, 'sortUrl': '栏目::/article,{"method":"POST","body":"section=local"}'};
    final (input, linkOnly) = rssSinglePage(post, rssCategories(post).values.single);
    expect(linkOnly, '$_origin/article');
    expect(await articleText(input, {'origin': feed, 'link': linkOnly, 'title': '栏目'}), '新闻正文');
    expect(requests.last.method, 'POST');
    expect(requests.last.body, 'section=local');
    expect((await debugSource(post, true, '').toList()).join(), isNot(contains('section=local')));
    await db.saveVariable(feed, '', '新频道');
    await expectLater(db.saveArticles(source, '分类', page.items), throwsFormatException);
    await expectLater(db.articleContent(source, link, '过期正文'), throwsFormatException);
    expect((await db.favorite(feed, link))!['content'], result.content);
  }));

  test('原版三个内置字典按序入库，提取 HTML 释义并移除跟踪资源和无效链接', () => connect(() async {
    final db = await _library();
    final raw = await File('android/app/src/main/assets/defaultData/dictRules.json').readAsString();
    await db.importRules('dictRule', (jsonDecode(raw) as List).cast<Map>());
    final rules = await db.rules('dictRules');
    expect(rules.map((rule) => rule['name']), ['海词中文', '海词英文', '百度汉语']);
    expect(rules.every((rule) => rule['enabled'] == true), isTrue);
    final before = requests.length;
    Future<String> lookup(Map rule) =>
        dictionaryLookup({...rule, 'urlRule': '$_origin/definition?q={{key}}'}, '雪&月');
    final chinese = await lookup(rules.first);
    expect(chinese, '<b>白雪</b><br><a href="$_origin/full">更多</a><a>无效</a>');
    expect(await lookup(rules.last), '<i>秋月</i>');
    final english = await lookup(rules[1]);
    expect(english, contains('<b>白雪</b>'));
    expect(english, isNot(contains('tracker')));
    expect(await lookup({'showRule': '  '}), english);
    expect(await lookup({'showRule': '#missing@text'}), isEmpty);
    expect(requests.skip(before), hasLength(5));
    for (final request in requests.skip(before)) {
      expect(request.uri.queryParameters['q'], '雪&月');
      expect(request.authorization, isNull);
      expect(request.cookie, isNull);
    }
  }));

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
        '<p>雪花</p>',
      );
      expect(requests.last.uri.queryParameters['q'], '雪&月');
    }),
  );
}
