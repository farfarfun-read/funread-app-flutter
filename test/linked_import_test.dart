import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/rule_subscriptions.dart';
import 'package:funread_app_flutter/source_reader.dart';

final class _RealHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const first = 'https://first.invalid/rules?token=private';
  const second = 'https://second.invalid/list#requestWithoutUA';
  const data = '[{"regex":"甲","replaceSummary":"排版"}]';
  const paper = {
    'name': '排版测试', 'textColor': '#010203', 'textColorNight': '#eeeeee',
    'bgStr': '#ffffff', 'bgType': 0, 'bgTypeNight': 0, 'bgStrNight': '#222222',
  };

  test('未指定类型的本地配置 ZIP 按内容区分排版与普通 JSON，包括无图片的排版和同名规则文件', () async {
    for (final images in [<String, Uint8List>{}, {'bgStr': utf8.encode('test-picture')}]) {
      final document = await sharedConfigArchive(await exportReaderPackage(paper, images));
      expect(document.layout!['config']['name'], '排版测试');
      expect(document.layout!['assets'].keys, images.keys);
      expect(document.json, isNull);
    }
    const rule = '{"name":"单条","pattern":"甲"}';
    for (final name in ['readConfig.json', 'replaceRule.json']) {
      final zip = await sharedJsonArchive(utf8.encode(rule), name: name);
      expect(await sharedConfigArchive(zip), (json: rule, layout: null));
    }
    for (final invalid in [utf8.encode(data), Uint8List.fromList([80, 75, 3, 4, 0])]) {
      await expectLater(sharedConfigArchive(invalid), throwsFormatException);
    }
  });

  test('一键自动识别 ZIP 和二进制排版，普通 JSON 压缩包仍走规则预览，每条只下载一次', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final site = 'http://127.0.0.1:${server.port}';
    final layout = await exportReaderPackage(paper, {'textFont': utf8.encode('OTTOtest')});
    final rules = await sharedJsonArchive(utf8.encode(data), name: 'rules.json');
    final requests = <(String, String?)>[];
    server.listen((request) async {
      final path = request.uri.path;
      requests.add((path, request.headers.value(HttpHeaders.userAgentHeader)));
      request.response.headers.contentType = switch (path) {
        '/zip' || '/rules' => ContentType('application', 'zip'),
        '/wrong' => ContentType.json,
        _ => ContentType.binary,
      };
      request.response.add(switch (path) {
        '/rules' => rules, '/plain' => utf8.encode(data), _ => layout,
      });
      await request.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      for (final path in ['zip', 'binary']) {
        final document = await sourceConfigDocument('$site/$path#requestWithoutUA');
        expect(document.json, isNull);
        expect(document.layout!['config']['name'], paper['name']);
        expect(document.layout!['assets']['textFont'], base64Encode(utf8.encode('OTTOtest')));
      }
      for (final path in ['plain', 'rules']) {
        expect(await sourceConfigDocument('$site/$path'), (json: data, layout: null));
      }
      await expectLater(sourceConfigDocument('$site/wrong'), throwsFormatException);
      await expectLater(sourceJson('$site/zip'), throwsFormatException);
    }, _RealHttp());
    expect(requests, [
      ('/zip', null), ('/binary', null), ('/plain', sourceUserAgent), ('/rules', sourceUserAgent),
      ('/wrong', sourceUserAgent), ('/zip', sourceUserAgent),
    ]);
  });

  test('五类规则入口识别内嵌、普通网址和同类型的一键链接，首个网址以外每级都要求确认', () async {
    for (final (path, kind) in [
      ('import/textTocRule', 'txtRule'), ('import/dictRule', 'dictRule'),
      ('import/replaceRule', 'replaceRule'), ('replace/importonline', 'replaceRule'),
      ('import/httpTTS', 'httpTts'), ('import/theme', 'theme'), ('import/detect', 'theme'),
    ]) {
      final events = <String>[];
      String link(String value) => 'funread://$path?src=${Uri.encodeQueryComponent(value)}';
      Future<String?> read(String input, {bool already = false, bool stop = false}) =>
          readRuleInput(input, kind, (site) async {
            events.add('confirm $site');
            return !stop || site == 'https://first.invalid';
          }, confirmedFirst: already, fetch: (url) async {
            events.add('get $url');
            return url == first ? second : data;
          });
      expect(await read(link(data)), data);
      expect(await read('  $data  '), data);
      expect(events, isEmpty);
      expect(await read(link(first)), data);
      expect(events, ['confirm https://first.invalid', 'get $first', 'confirm https://second.invalid', 'get $second']);
      events.clear();
      expect(await read(first, already: true), data);
      expect(events, ['get $first', 'confirm https://second.invalid', 'get $second']);
      events.clear();
      expect(await read(link(first), already: true, stop: true), isNull);
      expect(events, ['confirm https://first.invalid', 'get $first', 'confirm https://second.invalid']);
    }
  });

  test('书源和 RSS 只解析已确认地址的正文，不跟随返回的网址', () async {
    for (final kind in ['bookSource', 'rssSource', 'sources']) {
      final requests = <String>[];
      await expectLater(readRuleInput(first, kind, (_) async => true, fetch: (url) async {
        requests.add(url);
        return second;
      }), throwsFormatException);
      expect(requests, [first]);
    }
  });

  test('一键链接中的凭据、错配类型、重复 src 和私有地址在联网前拒绝', () async {
    for (final value in [
      'funread://user:private@import/theme?src=$first', 'funread://import:443/theme?src=$first',
      'funread://import/readConfig?src=$first', 'funread://replace/importonline?src=$first',
      'funread://import/theme?src=$first&src=$second', 'funread://import/theme?src=file:///private',
      'funread://import/theme?src=https://private@first.invalid', 'funread://import/theme',
    ]) {
      await expectLater(readRuleInput(value, 'theme', (_) async => fail('无效输入不应请求确认'),
          fetch: (_) async => fail('无效输入不能联网')),
          throwsA(isA<FormatException>().having((e) => e.toString(), 'error', isNot(contains('private')))));
    }
  });

  test('回环服务仅在指定的一层省略 UA，下载时没有 Cookie 或授权头', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final site = 'http://127.0.0.1:${server.port}';
    final requests = <(String, String?)>[];
    final origins = <String>[];
    server.listen((request) async {
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      expect(request.cookies, isEmpty);
      requests.add((request.uri.path, request.headers.value(HttpHeaders.userAgentHeader)));
      request.response.headers.contentType = ContentType.text;
      request.response.write(switch (request.uri.path) {
        '/one' => '$site/two?token=private#requestWithoutUA',
        '/two' => '$site/three',
        _ => data,
      });
      await request.response.close();
    });
    final result = await HttpOverrides.runWithHttpOverrides(
        () => readRuleInput('$site/one', 'replaceRule', (origin) async {
          origins.add(origin);
          return true;
        }), _RealHttp());
    expect(result, data);
    expect(origins, [site, site, site]);
    expect(requests, [('/one', sourceUserAgent), ('/two', null), ('/three', sourceUserAgent)]);
  });

  test('内置朗读引擎可导入，只有内置百度旧地址升级 HTTPS，外部 HTTP 引擎仍拒绝', () async {
    final root = await Directory.systemTemp.createTemp('fr-speech-defaults-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const dir = 'android/app/src/main/assets/defaultData';
    final original = await rootBundle.loadString('$dir/httpTTS.json');
    final text = await defaultRuleInput('httpTts');
    expect(text, original.replaceFirst('http://tts.baidu.com/text2audio,', 'https://tts.baidu.com/text2audio,'));
    final engines = (jsonDecode(text) as List).cast<Map>();
    expect(engines.map((row) => row['id']), [-100, -29]);
    expect(engines.every((row) => importKind(row.keys.cast<String>().toList()) == 'httpTts'), isTrue);
    expect(await db.importRules('httpTts', engines), 2);
    final saved = await db.speechEngines();
    for (final engine in engines) {
      expect(saved.singleWhere((row) => row['id'] == engine['id'])['url'], engine['url']);
    }
    await expectLater(db.importRules('httpTts', [{'name': '外部', 'id': 3, 'url': 'http://example.invalid'}]),
        throwsFormatException);
    expect(await db.speechEngines(), saved);
    expect(await defaultRuleInput('txtRule'), await rootBundle.loadString('$dir/txtTocRule.json'));
    expect(await defaultRuleInput('dictRule'), await rootBundle.loadString('$dir/dictRules.json'));
  });

  test('替换规则订阅首个已选站点只请求一次，后续每级需同意且重新核验订阅', () async {
    const row = {'id': 7, 'name': '排版', 'type': 2, 'url': first};
    var current = <Map>[row];
    final events = <String>[];
    Future<String> read({bool allow = true, bool edit = false, bool remove = false}) async {
      final result = await readRuleSubscription(row, () async => current, (url) async {
        events.add('get $url');
        if (url == first) return ' $second\n';
        if (remove) current.clear();
        return data;
      }, confirmLink: (host) async {
        events.add('confirm $host');
        if (edit) current = [{...row, 'name': '已更改'}];
        return allow;
      });
      expect(result.expected, 'replaceRule');
      return result.data;
    }
    expect(await read(), data);
    expect(events, ['get $first', 'confirm https://second.invalid', 'get $second']);
    for (final edit in [false, true]) {
      events.clear();
      await expectLater(read(allow: edit, edit: edit), throwsFormatException);
      expect(events, ['get $first', 'confirm https://second.invalid']);
    }
    current = [row];
    events.clear();
    await expectLater(read(remove: true), throwsFormatException);
    expect(events, ['get $first', 'confirm https://second.invalid', 'get $second']);
  });

  test('嵌套网址拒绝凭据、私有文件、循环和未确认的额外请求，报错隐藏请求参数', () async {
    for (final target in ['http://private@second.invalid', 'file:///private', '$first#other', 'throw']) {
      final requests = <String>[];
      final hosts = <String>[];
      await expectLater(linkedJsonDocument(first, (host) async {
        hosts.add(host);
        return true;
      }, fetch: (url) async {
        requests.add(url);
        if (target == 'throw') throw FormatException(url);
        return target;
      }), throwsA(isA<FormatException>().having((e) => e.toString(), 'error', isNot(contains('private')))));
      expect(requests, [first]);
      expect(hosts, ['https://first.invalid']);
    }
    expect(await linkedJsonDocument(first, (_) async => false, fetch: (_) async => fail('拒绝后不允许下载')), isNull);
    expect(await linkedJsonDocument(data, (_) async => fail('内嵌内容不需要联网')), data);
  });
}
