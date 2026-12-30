import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/rule_subscriptions.dart';
import 'package:funread_app_flutter/source_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const first = 'https://first.invalid/rules?token=private';
  const second = 'https://second.invalid/list#requestWithoutUA';
  const data = '[{"regex":"甲","replaceSummary":"排版"}]';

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
