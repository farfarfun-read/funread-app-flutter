import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/share_json.dart';
import 'package:funread_app_flutter/source_login.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:funread_app_flutter/source_session.dart';
import 'package:funread_app_flutter/library_home.dart' show defaultRuleInput;

const _fixture = ['fixtureProject', 'fixtureAccess', 'fixtureSecret'];
const _endpoint = 'https://nls-gateway.cn-shanghai.aliyuncs.com/stream/v1/tts';

final class _Headers extends Fake implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }
}

final class _SpeechRequest extends Fake implements HttpClientRequest {
  _SpeechRequest(String url, [this.method = 'POST']) : uri = Uri.parse(url);
  @override
  final String method;
  @override
  final Uri uri;
  @override
  final _Headers headers = _Headers();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map engine;
  late List<http.Request> requests;
  late MockClient transport;
  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('speech-authorize-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final bundled = jsonDecode(await defaultRuleInput('httpTts')) as List;
    await db.importRules('httpTts', bundled.cast<Map>());
    final rows = await db.speechEngines();
    engine = rows.singleWhere((row) => row['id'] == -29);
    final baidu = rows.singleWhere((row) => row['id'] == -100);
    final request = speechRequest(baidu, 'a&b', 15);
    expect(request, startsWith('https://tts.baidu.com/text2audio,'));
    expect(jsonDecode(request.substring(request.indexOf(',') + 1))['body'], contains('tex=a%2526b&spd=6'));
  });
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    requests = [];
    transport = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({'Token': {
        'Id': 'fixtureToken', 'ExpireTime': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
      }}), 200);
    });
    addTearDown(transport.close);
  });

  test('只为未改动的内置阿里云规则申请令牌，不存长期密钥，令牌仅发送至固定的合成地址', () async {
    expect(await AliyunSpeech.matches(engine), true);
    await expectLater(onlineSpeech(engine, 'fixture', 10, (_) {}), throwsFormatException);
    await AliyunSpeech.login(engine, _fixture, current: () => true, client: transport);
    final call = requests.single;
    expect(call.method, 'GET');
    expect(call.followRedirects, false);
    expect(call.url.origin, 'https://nls-meta.cn-shanghai.aliyuncs.com');
    expect(call.url.path, '/');
    expect(call.url.toString(), isNot(contains(_fixture[0])));
    expect(call.url.toString(), isNot(contains(_fixture[2])));
    expect(call.body, isEmpty);
    final query = call.url.queryParameters;
    expect(query['Action'], 'CreateToken');
    expect(query['Version'], '2019-02-28');
    expect(query['RegionId'], 'cn-shanghai');
    expect(query['SignatureNonce'], isNotEmpty);
    expect(query['Signature'], isNotEmpty);
    expect(query['Timestamp'], endsWith('Z'));
    final stored = (await const FlutterSecureStorage().readAll()).values.single;
    for (final value in _fixture.skip(1)) {
      expect(stored, isNot(contains(value)));
    }
    final session = (await AliyunSpeech.read(engine))!;
    final source = speechLoginSource(engine)!;
    expect(await sourceCookie(source, loginOrigin(source)), isNull);
    const text = '测试"、换行\n]] {{speakText}}';
    final target = session.request(text, 10);
    expect(target, startsWith('$_endpoint,'));
    final options = jsonDecode(target.substring(target.indexOf(',') + 1));
    expect(options['body'], {'appkey': _fixture[0], 'text': text, 'format': 'mp3', 'volume': 100, 'speech_rate': -200});
    expect(target, isNot(contains('fixtureToken')));
    final request = _SpeechRequest(_endpoint);
    await session.authorize(request, engine);
    expect(request.headers.values, {'X-NLS-Token': 'fixtureToken'});
    for (final other in [_SpeechRequest(_endpoint, 'GET'), _SpeechRequest('$_endpoint/other'),
        _SpeechRequest('https://example.invalid/stream/v1/tts')]) {
      await expectLater(session.authorize(other, engine), throwsFormatException);
      expect(other.headers.values, isEmpty);
    }
    for (final changed in [
      {...engine, 'id': -30},
      {...engine, 'name': '另一个引擎'},
      {...engine, 'lastUpdateTime': engine['lastUpdateTime'] + 1},
      {...engine, 'url': 'https://example.invalid/stream/v1/tts'},
      {...engine, 'loginUrl': 'function login(){}'},
      {...engine, 'loginUi': '[]'},
      {...engine, 'loginCheckJs': 'true'},
      {...engine, 'header': '{}'},
      {...engine, 'jsLib': 'var a = 1'},
    ]) {
      expect(await AliyunSpeech.read(changed), isNull);
    }
    final exported = jsonEncode(speechEngineRecord(engine));
    expect(exported, isNot(contains('fixture')));
    await clearSpeechLogin(engine);
    expect(await AliyunSpeech.read(engine), isNull);
    final queued = _SpeechRequest(_endpoint);
    await expectLater(session.authorize(queued, engine), throwsFormatException);
    expect(queued.headers.values, isEmpty);
  });

  test('阿里云令牌失效后不重发文本，过时响应不影响新令牌', () async {
    await AliyunSpeech.login(engine, _fixture, current: () => true, client: transport);
    final old = (await AliyunSpeech.read(engine))!;
    Stream<List<int>> failure(int code) => Stream.value(utf8.encode(jsonEncode({'status': code})));
    await old.checkError(engine, 400, failure(40000002));
    expect(await AliyunSpeech.read(engine), isNotNull);
    await old.checkError(engine, 400, failure(40000001));
    expect(await AliyunSpeech.read(engine), isNull);
    final client = MockClient((_) async => http.Response(jsonEncode({'Token': {
      'Id': 'second', 'ExpireTime': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
    }}), 200));
    addTearDown(client.close);
    await AliyunSpeech.login(engine, _fixture, current: () => true, client: client);
    await old.checkError(engine, HttpStatus.unauthorized, const Stream.empty());
    final current = (await AliyunSpeech.read(engine))!;
    expect(jsonDecode(current.loginHeader)['X-NLS-Token'], 'second');
    expect(requests, hasLength(1));
  });

  test('取消、过期、重定向和服务错误均不保留令牌，错误消息不回显请求或响应', () async {
    await AliyunSpeech.login(engine, _fixture, current: () => false, client: transport);
    expect(await AliyunSpeech.read(engine), isNull);
    for (final response in [
      http.Response('fixtureSecret', 200),
      http.Response('{"Token":{"Id":"fixtureToken","ExpireTime":1}}', 200),
      http.Response('fixtureSecret', 302, headers: {'Location': 'https://example.invalid/'}),
      http.Response('fixtureSecret', 400),
    ]) {
      final client = MockClient((_) async => response);
      addTearDown(client.close);
      await expectLater(AliyunSpeech.login(engine, _fixture, current: () => true, client: client),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', isNot(contains('fixture')))));
      expect(await AliyunSpeech.read(engine), isNull);
    }
    await expectLater(AliyunSpeech.login({...engine, 'jsLib': 'var a = 1'}, _fixture,
        current: () => true, client: transport), throwsFormatException);
    expect(requests, hasLength(1));
  });

  testWidgets('内置引擎登录遮盖秘密，提交前明确显示服务，取消时不触发网络', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showSpeechLogin(context, engine, ifNeeded: true), child: const Text('朗读引擎'),
    )))));
    await tester.tap(find.text('朗读引擎'));
    final fields = find.byType(EditableText);
    for (var i = 0; i < 100 && fields.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(3));
    expect(tester.widgetList<TextField>(find.byType(TextField)).map((field) => field.decoration!.labelText),
        ['AppKey', 'AccessKeyId', 'AccessKeySecret']);
    expect(tester.widgetList<EditableText>(fields).every((field) => field.controller.text.isEmpty), isTrue);
    expect(tester.widget<EditableText>(fields.last).obscureText, true);
    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();
    expect(find.textContaining('nls-meta.cn-shanghai.aliyuncs.com'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(3));
    expect(await tester.runAsync(() => AliyunSpeech.read(engine)), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
