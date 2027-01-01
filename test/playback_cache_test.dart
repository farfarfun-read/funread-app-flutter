import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app/playback_cache.dart';
import 'package:funread_app/source_session.dart';

final class _RealHttp extends HttpOverrides {
  _RealHttp([this.cert]);
  final String? cert;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(cert == null ? context : (SecurityContext()..setTrustedCertificates(cert!)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final clip = List.generate(1024, (i) => i % 251);
  final calls = <({String path, String? agent, String? cookie, String? range})>[];
  late Directory root, folder;
  late HttpServer server;
  late HttpClient player;
  late PlaybackCache cache;
  late Uri base;
  late Completer<void> release;
  late Map source;

  Future<void> origin(HttpRequest request) async {
    final path = request.uri.path;
    final range = request.headers.value('range');
    final cookie = request.headers.value('cookie');
    calls.add((path: path, agent: request.headers.value('user-agent'), cookie: cookie, range: range));
    final out = request.response;
    out.bufferOutput = false;
    out.headers.set('content-type', 'audio/wav');
    out.headers.set('accept-ranges', 'bytes');
    if (path.startsWith('/video')) out.headers.set('content-type', 'video/webm');
    if (path == '/video-private') out.headers.set('cache-control', 'private');
    if (path == '/private') out.headers.set('cache-control', 'no-store');
    if (path == '/expired') out.headers.set('cache-control', 'max-age=0');
    if (path == '/html') out.headers.set('content-type', 'text/html');
    if (path == '/identity') out.headers.set('content-encoding', 'identity');
    if (path == '/cookie') out.headers.set('set-cookie', 'sid=changed; Secure; Path=/');
    if (path == '/redirect') {
      await out.redirect(base.resolve('/elsewhere'));
      return;
    }
    if (path == '/same') {
      await out.redirect(Uri.parse('/cookie'));
      return;
    }
    if (range == 'bytes=1024-') {
      out.statusCode = 416;
      out.headers.set('content-range', 'bytes */1024');
    } else if (range == 'bytes=7-9') {
      out.statusCode = 206;
      out.headers.set('content-range', 'bytes 7-9/1024');
      out.contentLength = 3;
      out.add(clip.sublist(7, 10));
    } else {
      if (range == 'bytes=0-') {
        out.statusCode = 206;
        out.headers.set('content-range', 'bytes 0-1023/1024');
      }
      if (path != '/chunked') out.contentLength = clip.length;
      if (path == '/single') {
        out.add(clip);
        await out.close();
        return;
      }
      if (request.method == 'GET') {
        out.add(clip.sublist(0, 50));
        if (path == '/slow' || path == '/video-slow') {
          await out.flush();
          await release.future;
        }
        out.add(clip.sublist(50));
      }
    }
    await out.close();
  }

  Future<void> connect(Future<void> Function() run) => HttpOverrides.runWithHttpOverrides(() async {
    calls.clear();
    root = await Directory.systemTemp.createTemp('funread-audio-cache-');
    folder = Directory('${root.path}/funread-audio');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
    source = {
      'bookSourceUrl': base.toString(), 'lastUpdateTime': 1,
      'header': {'User-Agent': 'Audio/526', 'Cookie': 'sid=never'},
    };
    release = Completer<void>();
    server.listen(origin);
    player = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    cache = PlaybackCache(cache: () async => root, capacity: 2048);
    try {
      await run();
    } finally {
      if (!release.isCompleted) release.complete();
      player.close(force: true);
      await cache.clear();
      await server.close(force: true);
      await root.delete(recursive: true);
    }
  }, _RealHttp());

  Future<Uri> open(String path) async => (await cache.open(base.resolve(path), source)).uri;
  Future<HttpClientResponse> load(Uri stream, {String? range, String method = 'GET', bool web = false}) async {
    final request = await player.openUrl(method, stream);
    if (range != null) request.headers.set('range', range);
    if (web) request.headers.set('origin', 'https://example.invalid');
    return request.close().timeout(const Duration(seconds: 5));
  }

  Future<List<int>> read(Uri stream, {int status = 200, String? range, String? responseRange,
      String method = 'GET', bool web = false}) async {
    final response = await load(stream, range: range, method: method, web: web);
    expect(response.statusCode, status);
    expect(response.headers.value('content-range'), responseRange);
    expect(response.headers.value('cache-control'), 'no-store');
    expect(response.headers.value('set-cookie'), isNull);
    return response.fold<List<int>>([], (all, part) => all..addAll(part));
  }

  test('公开视频完整缓存，重启可拖动和删除，临时片段、私有响应及分段清单不落盘', () => connect(() async {
    PlaybackCache videos() => PlaybackCache(video: true, cache: () async => root, capacity: 2048);
    cache = videos();
    source = {'sourceUrl': base.toString(), 'header': {'Cookie': 'secret', 'Authorization': 'secret'}};
    const path = '/video?token=secret';
    final stream = await open(path);
    expect(await read(stream), clip);
    expect(cache.cached.value, isTrue);
    await cache.stop(stream);
    cache = videos();
    final again = await open(path);
    expect(await read(again, range: 'bytes=7-9', status: 206, responseRange: 'bytes 7-9/1024'), clip.sublist(7, 10));
    expect(calls.single.cookie, isNull);
    expect(cache.cached.value, isTrue);
    final directory = Directory('${root.path}/funread-video');
    expect((await directory.list().single).path, isNot(contains('secret')));
    await cache.removeCurrent();
    expect(await directory.list().isEmpty, isTrue);
    expect(await read(await open('/video-private')), clip);
    expect(await directory.list().isEmpty, isTrue);
    expect(await open('/list.m3u8'), base.resolve('/list.m3u8'));
    expect(await read(await open(path)), clip);
    expect(calls.length, 3);
    await cache.purge();
    expect(await directory.list().isEmpty, isTrue);
  }));

  test('系统回收正在写入的视频临时文件，不截断播放器收到的内容', () => connect(() async {
    cache = PlaybackCache(video: true, cache: () async => root);
    final directory = Directory('${root.path}/funread-video');
    final stream = await open('/video-slow');
    final pending = read(stream);
    for (var attempt = 0; attempt < 200; attempt++) {
      final files = await directory.list().toList();
      if (files.isNotEmpty && (await files.single.stat()).size > 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await (await directory.list().single).delete();
    release.complete();
    expect(await pending, clip);
    expect(cache.cached.value, isFalse);
  }));

  test('两回重播只请求两次，整段、后缀和越界拖动按 Range 返回，停止释放回环和文件', () => connect(() async {
    final first = await open('/one.wav?token=private');
    expect(first.host, '127.0.0.1');
    expect(first.toString(), isNot(contains('private')));
    expect(await read(first.replace(path: '/bad'), status: 404), isEmpty);
    expect(await read(first.replace(query: 'bad'), status: 404), isEmpty);
    expect(await read(first, web: true, status: 404), isEmpty);
    expect(await read(first, method: 'POST', status: 405), isEmpty);
    expect(await read(first, range: 'bytes=0-2,4-9', status: 416), isEmpty);
    expect(calls, isEmpty);
    expect(await read(first), clip);
    expect(await read(first, range: 'bytes=7-9', status: 206, responseRange: 'bytes 7-9/1024'), clip.sublist(7, 10));
    expect(await read(await open('/two.wav')), clip);
    final again = await open('/one.wav?token=private');
    expect(again, isNot(first));
    expect(await read(again), clip);
    expect(await read(again, method: 'HEAD'), isEmpty);
    for (final range in ['bytes=1017-', 'bytes=-7', 'bytes=1017-9999']) {
      expect(await read(again, range: range, status: 206, responseRange: 'bytes 1017-1023/1024'), clip.sublist(1017));
    }
    for (final range in ['bytes=1024-', 'bytes=5-1', 'bytes=-', 'bytes=-0', 'bytes=0-1,5-9', 'other']) {
      expect(await read(again, range: range, status: 416, responseRange: 'bytes */1024'), isEmpty);
    }
    expect(calls.map((r) => r.path), ['/one.wav', '/two.wav']);
    expect(calls.every((r) => r.cookie == null && r.agent == 'Audio/526'), isTrue);
    final files = await folder.list().toList();
    expect(files, hasLength(2));
    expect(files.every((f) => RegExp(r'^track-[a-f0-9]{32}\.bin$').hasMatch(f.uri.pathSegments.last)), isTrue);
    await cache.clear();
    expect(await folder.list().isEmpty, isTrue);
    await expectLater(load(again), throwsA(isA<IOException>()));
    expect(await read(await open('/one.wav?token=private')), clip);
    expect(calls, hasLength(3));
  }));

  test('未缓存和已缓存的音频均拒绝空、倒序、多段及整型溢出 Range，不多取整章', () => connect(() async {
    final stream = await open('/identity');
    const tooBig = '9223372036854775808';
    for (final known in [false, true]) {
      for (final value in [
        'bytes=-', 'bytes=-0', 'bytes=7-1', 'bytes=1-2,5-6', 'bytes=$tooBig-', 'bytes=0-$tooBig',
        'bytes=-$tooBig', 'bytes= 2-3', 'units=1-2',
      ]) {
        expect(await read(stream, range: value, status: 416, responseRange: known ? 'bytes */1024' : null), isEmpty);
      }
      expect(calls, hasLength(known ? 1 : 0));
      expect(await read(stream), clip);
    }
    const largest = '9223372036854775807';
    for (final value in ['bytes=-$largest', 'BYTES=0-$largest', 'bytes=0-']) {
      expect(await read(stream, range: value, status: 206, responseRange: 'bytes 0-1023/1024'), clip);
    }
    expect(calls, hasLength(1));
  }));

  test('透传上游 Range 和 416，仅完整的响应可复用，HEAD 和不可缓存资源不写入', () => connect(() async {
    final stream = await open('/one.wav');
    expect(await read(stream, method: 'HEAD'), isEmpty);
    expect(await read(stream, range: 'bytes=7-9', status: 206, responseRange: 'bytes 7-9/1024'), [7, 8, 9]);
    expect(await read(stream, range: 'bytes=1024-', status: 416, responseRange: 'bytes */1024'), isEmpty);
    expect(await read(stream, range: 'bytes=0-', status: 206, responseRange: 'bytes 0-1023/1024'), clip);
    expect(await read(stream), clip);
    expect(calls.map((r) => r.range), [null, 'bytes=7-9', 'bytes=1024-', 'bytes=0-']);
    for (final name in ['private', 'expired', 'html', 'cookie', 'chunked']) {
      final uri = await open('/$name');
      expect(await read(uri), clip);
      expect(await read(uri), clip);
      expect(calls.where((r) => r.path == '/$name'), hasLength(2));
    }
    expect((await folder.list().toList()), hasLength(1));
  }));

  test('按访问顺序淘汰，签名、书源修订、公共请求头和登录变动均隔离缓存', () => connect(() async {
    for (final path in ['one', 'two', 'one', 'three', 'two']) {
      expect(await read(await open('/$path')), clip);
    }
    expect(calls.map((r) => r.path), ['/one', '/two', '/three', '/two']);
    expect(await folder.list().length, 2);
    expect(await read(await open('/two?token=abc')), clip);
    source['lastUpdateTime'] = 2;
    expect(await read(await open('/two?token=abc')), clip);
    source['header'] = {'User-Agent': 'Audio/527'};
    final track = await open('/two?token=abc');
    expect(await read(track), clip);
    expect(calls, hasLength(7));
    await cache.invalidate();
    expect(await folder.list().isEmpty, isTrue);
    expect(await read(track), clip);
    expect(calls, hasLength(8));
    expect(calls.last.agent, 'Audio/527');
  }));

  test('首包在响应结束前可播放，断流前后均不能把半首写为完整缓存', () => connect(() async {
    final stream = await open('/slow');
    final response = await load(stream);
    final bytes = await response.first.timeout(const Duration(seconds: 2));
    expect(bytes, clip.take(50));
    await cache.clear().timeout(const Duration(seconds: 2));
    release.complete();
    expect(await folder.list().isEmpty, isTrue);
    expect(await read(await open('/slow')), clip);
    expect(calls, hasLength(2));
  }));

  test('缓存目录未就绪先播放首包，清理期间完成的目录初始化不能写回旧音频', () => connect(() async {
    final dir = Completer<Directory>();
    final started = Completer<void>();
    cache = PlaybackCache(cache: () {
      started.complete();
      return dir.future;
    });
    try {
      final chunks = StreamIterator(await load(await open('/slow')));
      expect(await chunks.moveNext().timeout(const Duration(seconds: 2)), isTrue);
      expect(chunks.current, clip.take(50));
      final received = [...chunks.current];
      await started.future.timeout(const Duration(seconds: 2));
      final cleanup = cache.purge();
      dir.complete(root);
      await cleanup.timeout(const Duration(seconds: 2));
      expect(await folder.list().isEmpty, isTrue);
      release.complete();
      while (await chunks.moveNext()) {
        received.addAll(chunks.current);
      }
      expect(received, clip);
      expect(await folder.list().isEmpty, isTrue);
      expect(calls, hasLength(1));
    } finally {
      if (!dir.isCompleted) dir.complete(root);
    }
  }));

  test('停止和切章不等待缓存目录，短响应也能立即播放，已取消的音频不落盘', () => connect(() async {
    final dir = Completer<Directory>();
    final started = Completer<void>();
    cache = PlaybackCache(cache: () {
      started.complete();
      return dir.future;
    });
    try {
      final body = await load(await open('/single'));
      final first = await body.first.timeout(const Duration(seconds: 2));
      expect(first, isNotEmpty);
      expect(first, clip.take(first.length));
      await started.future.timeout(const Duration(seconds: 2));
      await cache.clear().timeout(const Duration(seconds: 2));
      dir.complete(root);
      expect(await read(await open('/two')), clip);
      expect(await folder.list().length, 1);
      expect(await read(await open('/single')), clip);
      expect(calls.map((r) => r.path), ['/single', '/two', '/single']);
    } finally {
      if (!dir.isCompleted) dir.complete(root);
    }
  }));

  test('播放中手动清理立即移除临时文件，正在传输的音频不中断也不重新写入', () => connect(() async {
    final stream = await open('/slow');
    final incoming = await load(stream);
    final chunks = StreamIterator(incoming);
    expect(await chunks.moveNext(), isTrue);
    final received = [...chunks.current];
    await cache.purge();
    expect(await folder.list().isEmpty, isTrue);
    release.complete();
    while (await chunks.moveNext()) {
      received.addAll(chunks.current);
    }
    expect(received, clip);
    expect(await folder.list().isEmpty, isTrue);
    expect(calls, hasLength(1));
    expect(await read(await open('/slow')), clip);
    expect(calls, hasLength(2));
  }));

  test('同站登录流播按当前会话取音频，登录响应不进缓存，跨站跳转不发送 Cookie', () => connect(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final cert = '${root.path}/cert.pem', key = '${root.path}/key.pem';
    final result = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=IP:127.0.0.1', '-keyout', key, '-out', cert,
    ]);
    expect(result.exitCode, 0, reason: result.stderr);
    final secure = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0,
        SecurityContext()..useCertificateChain(cert)..usePrivateKey(key));
    addTearDown(() => secure.close(force: true));
    secure.listen(origin);
    final url = Uri.parse('https://127.0.0.1:${secure.port}/track.wav');
    source.addAll({'bookSourceUrl': url.origin, 'enabledCookieJar': 1, #session: true});
    await HttpOverrides.runWithHttpOverrides(() async {
      final uri = (await cache.open(url, source)).uri;
      expect(await read(uri), clip);
      await saveSession(source, 'sid=one');
      expect(await read(uri), clip);
      await saveSession(source, 'sid=two');
      expect(await read(uri), clip);
      final same = (await cache.open(url.resolve('/same'), source)).uri;
      expect(await read(same), clip);
      expect(await sourceCookie(source, url), 'sid=changed');
      final cross = (await cache.open(url.resolve('/redirect'), source)).uri;
      expect(await read(cross, status: 502), isEmpty);
      expect(calls.map((r) => r.path), ['/track.wav', '/track.wav', '/track.wav', '/same', '/cookie', '/redirect']);
      expect(calls.map((r) => r.cookie), [null, 'sid=one', 'sid=two', 'sid=two', 'sid=two', 'sid=changed']);
      expect(await folder.list().length, 1);
    }, _RealHttp(cert));
  }));

  test('只清理专属临时文件，不跟随符号链接，离线文件和自适应播放跳过回环', () => connect(() async {
    await folder.create();
    final stale = await File('${folder.path}/track-${'a' * 32}.bin').writeAsString('stale');
    final other = await File('${folder.path}/mine').writeAsString('mine');
    final link = await Link('${folder.path}/track-${'b' * 32}.bin').create(other.path);
    final track = await open('/one');
    expect(await read(track), clip);
    expect(await stale.exists(), isFalse);
    final stored = (await folder.list(followLinks: false).where((f) => f is File && f.path != other.path).single);
    await stored.delete();
    await Link(stored.path).create(other.path);
    expect(await read(track), clip);
    expect(calls, hasLength(2));
    await cache.clear();
    expect(await link.exists(), isTrue);
    expect(await other.readAsString(), 'mine');
    expect((await cache.open(other.uri, const {})), (uri: other.uri, headers: null));
    for (final path in ['voice.M3U8?token=public', 'voice.mpd', 'list#stream.m3u8']) {
      final url = base.resolve(path);
      final adaptive = await cache.open(url, source);
      expect(adaptive.uri, url);
      expect(adaptive.headers, {'user-agent': 'Audio/526'});
    }
  }));
}
