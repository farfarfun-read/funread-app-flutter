import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/diagnostics.dart';
import 'package:funread_app_flutter/source_session.dart';
import 'package:funread_app_flutter/api.dart' show ScriptRequest;
import 'package:funread_app_flutter/source_reader.dart' show loginPost;
import 'package:funread_app_flutter/source_login.dart';

void main() {
  test('登录 Cookie 续期不延长 7 天授权，按路径、有效期和来源隔离，临时值不落盘', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = FlutterSecureStorage();
    const source = {
      'bookSourceUrl': 'https://fixture.invalid/books', 'enabledCookieJar': 1, 'lastUpdateTime': 8, #session: true,
    };
    final origin = loginOrigin(source);
    final page = origin.resolve('/books/index');
    await saveSession(source, 'sid=old; keep=1');
    final old = jsonDecode((await storage.readAll()).values.single);
    final request = (await sourceSession(source, page))!;
    await request.receive([
      'sid=rotated; Path=/; Max-Age=100000000; Domain=.fixture.invalid; Secure; HttpOnly',
      'flash=temporary; Path=/',
      'shelf=only-books; Max-Age=60',
      'keep=expired; Expires=Wed, 21 Oct 2015 07:28:00 GMT; Path=/',
      'other=invalid; Domain=other.invalid; Path=/',
      '__Host-bad=invalid; Path=/; Domain=fixture.invalid; Secure',
      '__Secure-bad=invalid; Path=/',
      'broken',
    ]);
    final saved = (await storage.readAll()).values.single;
    expect(saved, isNot(contains('temporary')));
    expect(saved, isNot(contains('sid=old')));
    final current = jsonDecode(saved);
    expect(current[2], old[2]);
    expect(current[3].first, ['sid', '/', 'rotated', old[2]]);
    expect(current[3].last[3], lessThan(old[2]));
    expect(await sourceCookie(source, page), 'shelf=only-books; sid=rotated; flash=temporary');
    for (final path in ['', '/other', '/books-two']) {
      expect(await sourceCookie(source, origin.resolve(path)), 'sid=rotated; flash=temporary');
    }
    expect(await sourceCookie(source, origin.replace(port: 8443)), isNull);
    expect(await sourceCookie({...source, 'lastUpdateTime': 9}, page), isNull);
    expect(await sourceCookie({...source, 'bookSourceUrl': 'https://fixture.invalid/another'}, page), isNull);
    await (await sourceSession(source, page))!.receive(['sid=; Max-Age=0; Path=/', 'flash=; Max-Age=0; Path=/']);
    expect(await sourceCookie(source, origin), isNull);
    expect(await sourceCookie(source, page), 'shelf=only-books');
  });

  test('并发 Cookie 更新互不覆盖，注销、重新登录和迟到的响应不会串会话', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const source = {
      'sourceUrl': 'https://rss.invalid/feed', 'enabledCookieJar': true, 'lastUpdateTime': 5, #session: true,
    };
    final page = loginOrigin(source);
    await saveSession(source, 'id=user');
    final first = (await sourceSession(source, page))!, second = (await sourceSession(source, page))!;
    await Future.wait([
      first.receive(['id=fresh; Path=/; Max-Age=120', 'one=1; Path=/']),
      second.receive(['id=stale; Path=/; Max-Age=120', 'two=2; Path=/']),
    ]);
    expect(await sourceCookie(source, page), 'id=fresh; one=1; two=2');
    final pending = (await sourceSession(source, page))!;
    await saveSession(source, null);
    await pending.receive(['id=replay; Path=/']);
    expect(await sourceCookie(source, page), isNull);
    await saveSession(source, 'id=next');
    await pending.receive(['id=previous; Path=/', 'stale=previous; Path=/']);
    expect(await sourceCookie(source, page), 'id=next');
    final rotation = (await sourceSession(source, page))!;
    await rotation.receive(['id=memory; Path=/']);
    expect(await sourceCookie(source, page), 'id=memory');
    final saved = (await const FlutterSecureStorage().readAll()).values.single;
    expect(saved, isNot(contains('memory')));
    expect(saved, isNot(contains('next')));
    await saveSession(source, null);
    expect(await sourceCookie(source, page), isNull);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> login(WidgetTester tester, Map source) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(
      onPressed: () => showSourceLogin(context, source), child: const Text('登录来源'),
    )))));
    await tap(tester, find.text('登录来源'));
  }

  testWidgets('手动登录可按来源查看和清除已保存的头，主动显示和复制前遮盖内容，日志不记录输入', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text']);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(() => diagnostics.clear(false));
    const source = {
      'bookSourceName': '本地书库', 'bookSourceUrl': 'https://fixture.invalid/books/',
      'enabledCookieJar': 1, 'lastUpdateTime': 9,
    };
    final other = {...source, 'bookSourceUrl': 'https://fixture.invalid/other/', #session: true};
    final origin = loginOrigin(source);
    await saveSession(source, 'sid=fixture');
    await saveSession(other, 'sid=other');
    await login(tester, source);
    await tap(tester, find.text('输入 Cookie'));
    expect(find.text('登录 本地书库'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TextFormField)).dx, 23);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, '');
    Future<void> option(String name) async {
      await tap(tester, find.byTooltip('更多'));
      await tap(tester, find.text(name));
    }
    await option('查看登录头');
    expect(find.textContaining('sid='), findsNothing);
    expect(find.text('拷贝内容'), findsNothing);
    await tap(tester, find.text('显示'));
    const header = '{"Cookie":"sid=fixture"}';
    expect(find.text(header), findsOneWidget);
    expect(copied, isEmpty);
    await tap(tester, find.text('隐藏'));
    expect(find.text(header), findsNothing);
    await tap(tester, find.text('显示'));
    await tap(tester, find.text('拷贝内容'));
    expect(copied, [header]);
    await option('删除登录头');
    expect(await sourceCookie({...source, #session: true}, origin), isNull);
    expect(await sourceCookie(other, origin), 'sid=other');
    await option('查看登录头');
    expect(find.text('尚未登录'), findsOneWidget);
    expect(find.text('显示'), findsNothing);
    await tap(tester, find.text('关闭'));
    await tester.enterText(find.byType(TextField), 'invalid-input-value');
    await tap(tester, find.byTooltip('确认'));
    await tap(tester, find.text('关闭'));
    await option('日志');
    expect(find.textContaining('来源登录'), findsOneWidget);
    expect(diagnostics.events.join(), isNot(contains('invalid-input-value')));
    expect(diagnostics.events.join(), isNot(contains('sid=')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sid=fresh');
    await tap(tester, find.byTooltip('确认'));
    expect(find.byType(SourceLoginFields), findsNothing);
    expect(await sourceCookie({...source, #session: true}, origin), 'sid=fresh');
    expect(await sourceCookie(source, origin), isNull);
  });

  testWidgets('来源表单不给旧版本登录头，非本站或格式损坏的地址仍允许手动管理', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const source = {
      'sourceName': '现场订阅', 'sourceUrl': 'https://fixture.invalid/channel/',
      'enabledCookieJar': true, 'lastUpdateTime': 4,
      'loginUrl': 'const login = () => source.putLoginHeader({Cookie:"sid="+result.User})',
      'loginUi': [{'name': 'User'}],
    };
    await saveSession({...source, 'lastUpdateTime': 3}, 'sid=old');
    expect(loginCookie(source, loginRows(source['loginUi']), ['local'], null), 'sid=local');
    await login(tester, source);
    await tap(tester, find.text('来源表单'));
    expect(find.text('登录 现场订阅'), findsOneWidget);
    await tap(tester, find.byTooltip('更多'));
    await tap(tester, find.text('查看登录头'));
    expect(find.text('尚未登录'), findsOneWidget);
    await tap(tester, find.text('关闭'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (final address in ['http://fixture.invalid', '//other.invalid', 'https://user@fixture.invalid', 'https://[']) {
      await login(tester, {...source, 'loginUrl': address});
      expect(find.text('网页登录'), findsNothing);
      expect(find.text('输入 Cookie'), findsOneWidget);
      await tap(tester, find.text('取消'));
    }
  });

  testWidgets('仅按钮的表单直接确认时关闭，不执行登录脚本也不移除已有会话', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const source = {
      'bookSourceUrl': 'https://fixture.invalid/books/', 'enabledCookieJar': true, 'lastUpdateTime': 1,
      'loginUrl': '@js:function login(){source.putLoginHeader({Cookie:"sid=unexpected"})}',
      'loginUi': [{'type': 'button', 'name': '打开', 'action': 'https://other.invalid/'}],
    };
    await saveSession(source, 'sid=original');
    await login(tester, source);
    await tap(tester, find.text('来源表单'));
    expect(find.byType(TextField), findsNothing);
    await tap(tester, find.byTooltip('确认'));
    expect(find.byType(SourceLoginFields), findsNothing);
    expect(await sourceCookie({...source, #session: true}, loginOrigin(source)), 'sid=original');
  });

  test('login form passes named values to local scripts and rejects outbound requests without leaking input', () {
    final rows = loginRows(jsonEncode([
      {'name': 'User'},
      {'name': 'Pass', 'type': 'password'},
      {'name': 'Apply', 'type': 'button', 'action': 'source.putLoginHeader({cookie:"user="+result.User})'},
    ]));
    expect(rows.map((row) => row['type']), ['text', 'password', 'button']);
    expect(loginRows('{'), isEmpty);
    final source = {
      'bookSourceUrl': 'https://example.org',
      'loginUrl': '@js:function login(){source.putLoginHeader(JSON.stringify({Cookie:"sid="+source.getLoginInfoMap().Pass}))}',
    };
    final input = ['reader', 'example-token', null];
    expect(loginCookie(source, rows, input, null), 'sid=example-token');
    expect(loginCookie(source, rows, input, 2), 'user=reader');
    for (final code in [
      'java.ajax(result.Pass)',
      'source.putLoginHeader({Authorization:result.Pass})',
      'throw new Error(result.Pass)',
    ]) {
      source['loginUrl'] = '<js>function login(){$code}</js>';
      expect(
        () => loginCookie(source, rows, input, null),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', isNot(contains(input[1])))),
      );
    }
  });

  test('form replay accepts one exact HTTPS POST and never exposes a rejected payload', () {
    const request = '/login,{"method":"POST","body":"password=example"}';
    final source = {
      'bookSourceUrl': 'https://example.org/',
      'loginUrl': '@js:function login(){source.putLoginHeader({Cookie:java.ajax(${jsonEncode(request)})})}',
    };
    expect(() => loginCookie(source, [], [], null, replies: {}), throwsA(isA<ScriptRequest>()));
    expect(loginPost(source, request), startsWith('https://example.org/login,'));
    expect(loginCookie(source, [], [], null, replies: {request: 'sid=ok'}), 'sid=ok');
    expect(() => loginCookie(source, [], [], null, replies: {'other': 'sid=ok'}), throwsFormatException);
    for (final input in [
      'https://other.invalid$request', 'http://example.org$request', 'https://user@example.org$request',
      request.replaceFirst('POST', 'GET'), request.replaceFirst('/login', '/login?secret=1'),
      request.replaceFirst('"body"', '"headers":{"Host":"other.invalid"},"body"'),
    ]) {
      expect(() => loginPost(source, input),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', isNot(contains('password')))));
    }
  });

  test('image verification requires a same-origin request and only replays the approved image once', () {
    String run(String url, Map replies) => loginCookie({
      'bookSourceUrl': 'https://example.org/',
      'loginUrl': '@js:function login(){source.putLoginHeader({Cookie:"sid="+java.getVerificationCode("$url")})}',
    }, [], [], null, replies: replies);
    const image = 'verification:/code';
    expect(() => run('/code', {}), throwsA(isA<ScriptRequest>().having((e) => e.address, 'image', image)));
    expect(run('/code', {image: '1234'}), 'sid=1234');
    expect(() => run('/new', {image: '1234'}), throwsFormatException);
    for (final address in ['https://other.invalid/code', 'http://example.org/code', '//other.invalid/code']) {
      expect(() => run(address, {}), throwsFormatException);
    }
  });

  test('each form POST needs a separate approval and replay stops after three steps', () {
    const first = '/step,{"method":"POST","body":"1","headers":{}}';
    const second = '/step,{"method":"POST","body":"token","headers":{}}';
    final source = {
      'bookSourceUrl': 'https://example.org/',
      'loginUrl': '''@js:function login(){
        const token=java.post('/step','1').body();
        source.putLoginHeader({Cookie:java.post('/step',token).body()});
      }''',
    };
    String run(Map replies) => loginCookie(source, [], [], null, replies: replies);
    expect(() => run({}), throwsA(isA<ScriptRequest>().having((e) => e.address, 'step', first)));
    expect(() => run({first:'token'}), throwsA(isA<ScriptRequest>().having((e) => e.address, 'step', second)));
    expect(run({first:'token',second:'sid=ok'}), 'sid=ok');
    expect(() => run({first:'token', '$first ': 'a', '$first  ': 'b'}), throwsFormatException);
  });

  test('only the active source can use its HTTPS login and cookie values never become other headers', () {
    final target = Uri.parse('https://example.org/api');
    final source = {'bookSourceUrl': 'https://example.org/a', 'enabledCookieJar': 1, 'lastUpdateTime': 2};
    expect(canUseSession(source, target), false);
    final active = {...source, #session: true};
    expect(canUseSession(active, target), true);
    expect(canUseSession(active, target.replace(port: 444)), false);
    expect(canUseSession(active, target.replace(host: 'sub.example.org')), false);
    expect(canUseSession(active, target.replace(scheme: 'http')), false);
    expect(canUseSession({...active, 'enabledCookieJar': 0}, target), false);
    expect(cookieHeader('a=abc==; session=ok'), 'a=abc==; session=ok');
    for (final raw in ['wrong', '', 's=abc\r\nX-Test: x']) {
      expect(() => cookieHeader(raw), throwsFormatException);
    }
  });

  testWidgets('web login confirms the active source with the original check icon', (tester) async {
    final calls = <String>[];
    final config = <String, dynamic>{
      'login': true,
      'progress': 0,
      'dimensions': [0, (56 * tester.view.devicePixelRatio).round(), 288],
      'elevation': 4.0,
      'primary': 0xff003344,
      'title': '登录 雪😀',
      'labels': {'ok': 'OK'},
      'check': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    };
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 288,
            height: 56,
            child: WebLoginActions(config: config, action: (name, data) => calls.add(name)),
          ),
        ),
      ),
    );
    await show();
    await tester.pumpAndSettle();
    expect(find.text('登录 雪😀'), findsOneWidget);
    await tester.tap(find.byTooltip('OK'));
    await tester.pumpAndSettle();
    expect(calls, ['confirm']);
  });

  testWidgets('browser updates document title without losing source or verification', (tester) async {
    final actions = <String>[];
    final config = <String, dynamic>{
      'progress': 0,
      'dimensions': [0, (56 * tester.view.devicePixelRatio).round(), 272],
      'elevation': 4.0,
      'primary': 0xff003344,
      'title': 'Loading',
      'subtitle': 'CI Web',
      'labels': {'ok': 'OK'},
      'check': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    };
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 272,
            height: 56,
            child: WebLoginActions(config: config, action: (name, data) => actions.add(name)),
          ),
        ),
      ),
    );
    await show();
    await tester.pumpAndSettle();
    expect(find.text('Loading'), findsOneWidget);
    config['title'] = 'CI Document 雪';
    await show();
    await tester.pumpAndSettle();
    expect(find.text('CI Document 雪'), findsOneWidget);
    expect(find.text('CI Web'), findsOneWidget);
    expect(find.text('Loading'), findsNothing);
    await tester.tap(find.byTooltip('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(actions, ['confirm', 'back']);
  });

  testWidgets('browser shares progress, full screen and pending action identifiers', (tester) async {
    final actions = <MethodCall>[];
    final config = <String, dynamic>{
      'progress': 20,
      'dimensions': [
        (24 * tester.view.devicePixelRatio).round(),
        (56 * tester.view.devicePixelRatio).round(),
        320,
      ],
      'elevation': 4.0,
      'primary': 0xff003344,
      'accent': 0xff440055,
      'title': 'Loading',
      'star': '',
      'labels': {'refresh': 'Reload', 'more': 'More'},
      'refresh': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    };
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: WebLoginActions(config: config, action: (name, data) => actions.add(MethodCall(name, data))),
      ),
    );
    await show();
    Future<void> send(String method, Object? data) async {
      config[method] = data;
      await show();
      await tester.pumpAndSettle();
    }

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(FractionallySizedBox)).dy, 80);
    await send('progress', 100);
    expect(find.byType(FractionallySizedBox), findsNothing);
    await send('dimensions', [0, 0, 320]);
    expect(find.byType(BackButton), findsNothing);
    await send('notice', {'id': 3, 'label': 'Open', 'text': 'First'});
    expect(actions.last.method, 'noticeTop');
    expect(actions.last.arguments['top'], greaterThan(0));
    await send('notice', {'id': 4, 'label': 'Open', 'text': 'Second'});
    expect(find.text('First'), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(actions.last.method, 'accept');
    expect(actions.last.arguments, {'id': 4});
    await send('notice', null);
    expect(find.text('Second'), findsNothing);
    await send('notice', {'id': 5, 'text': 'Checking'});
    await tester.pump(const Duration(milliseconds: 1500));
    expect(actions.last.method, 'dismiss');
    expect(actions.last.arguments, {'id': 5});
    await send('notice', null);
  });

  testWidgets('RSS exposes favorite only after article load and tracks saved state', (tester) async {
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final actions = <String>[];
    final config = <String, dynamic>{
      'progress': 0,
      'dimensions': [0, (56 * tester.view.devicePixelRatio).round(), 224],
      'elevation': 4.0,
      'primary': 0xff003344,
      'title': '文章',
      'star': '',
      'labels': {'refresh': '刷新', 'save': '收藏', 'saved': '已收藏'},
      'refresh': icon,
      'save': icon,
      'saved': icon,
    };
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 224,
            height: 56,
            child: WebLoginActions(config: config, action: (name, data) => actions.add(name)),
          ),
        ),
      ),
    );
    await show();
    await tester.pumpAndSettle();
    expect(find.byTooltip('收藏'), findsNothing);
    await tester.tap(find.byTooltip('刷新'));
    for (final entry in {'save': '收藏', 'saved': '已收藏'}.entries) {
      config['star'] = entry.key;
      await show();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(entry.value));
    }
    expect(actions, ['refresh', 'favorite', 'favorite']);
  });

  testWidgets('source login keeps duplicate names ordered, masks secrets and routes buttons', (tester) async {
    final calls = <MethodCall>[];
    final config = <String, dynamic>{
      'title': '登录 雪',
      'labels': {'ok': '提交', 'more': '更多', 'header': '登录头', 'remove': '删除登录头', 'log': '日志'},
      'check': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
      'text': 0xff333333,
      'background': 0xffffffff,
      'primary': 0xff223344,
      'accent': 0xff2244aa,
      'button': 0x63acacac,
      'pressed': 0x63858585,
      'rows': [
        {'index': 0, 'type': 'text', 'title': 'User', 'value': '雪'},
        {'index': 1, 'type': 'password', 'title': 'Pass', 'value': 'demo'},
        {'index': 2, 'type': 'button', 'title': 'Check', 'grow': 1.0},
        {'index': 3, 'type': 'button', 'title': 'Help', 'wrap': true},
        {'index': 4, 'type': 'unknown'},
        {'index': 5, 'type': 'text', 'title': 'User', 'value': '雪'},
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginFields(
          config: config,
          action: (name, data) async {
            calls.add(MethodCall(name, data));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    expect(fields, findsNWidgets(3));
    expect(tester.widget<EditableText>(fields.at(1)).enableIMEPersonalizedLearning, false);
    expect(tester.widget<EditableText>(fields.first).enableIMEPersonalizedLearning, true);
    expect(tester.getTopLeft(find.byType(TextFormField).first).dx, 7);
    expect(tester.widget<EditableText>(fields.first).style.fontSize, 18);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.decoration!.floatingLabelStyle!.color, const Color(0xff2244aa));
    final button = tester.widget<Material>(
      find.byWidgetPredicate((widget) => widget is Material && widget.color == const Color(0x63acacac)).last,
    );
    expect(button.borderRadius, BorderRadius.circular(16));
    expect(button.color, const Color(0x63acacac));
    expect(tester.renderObject<RenderParagraph>(find.text('Help')).didExceedMaxLines, isFalse);
    expect(tester.widget<EditableText>(fields.at(1)).obscureText, isTrue);
    expect(tester.getCenter(find.text('Help')).dy, greaterThan(tester.getCenter(find.text('Check')).dy));
    await tester.tap(fields.first);
    await tester.pumpAndSettle();
    final editor = find.semantics.byAction(ui.SemanticsAction.setText).evaluate().first;
    editor.owner!.performAction(editor.id, ui.SemanticsAction.setText, '一\n二');
    await tester.pump();
    await tester.enterText(fields.last, 'last');
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    final values = ['一\n二', 'demo', null, null, null, 'last'];
    expect(calls.single.method, 'button');
    expect(calls.single.arguments, {'index': 2, 'values': values});
    for (final action in {'登录头': 'header', '删除登录头': 'remove', '日志': 'log'}.entries) {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action.key));
      await tester.pumpAndSettle();
      expect(calls.last.method, action.value);
      expect(calls.last.arguments, isNull);
    }
    tester.widget<EditableText>(fields.last).controller.text = 'updated';
    await tester.tap(find.byTooltip('提交'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'submit');
    expect(calls.last.arguments, {
      'values': [...values.take(5), 'updated'],
    });
    expect(calls.first.arguments, {'index': 2, 'values': values});
  });
}
