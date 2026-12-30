import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/import_rows.dart';
import 'package:funread_app_flutter/library_home.dart' show sharedConfig;
import 'package:funread_app_flutter/rule_subscriptions.dart';

const legacy = {
  'id': '731526', 'replaceSummary': '排版回放526', 'regex': '甲', 'replacement': '乙',
  'enable': false, 'isRegex': false, 'serialNumber': '-9', 'useTo': '山河',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('分享和规则订阅识别旧版格式，新旧字段同在时已有 pattern 优先', () async {
    const modern = {'id': 7, 'name': '新版', 'pattern': '丙', 'regex': '忽略', 'enable': false};
    final body = jsonEncode([legacy, modern]);
    expect(sharedConfig(body), isTrue);
    final row = {'id': 1, 'name': '排版', 'type': 2, 'url': body};
    final result = await readRuleSubscription(row, () async => [row], (_) async => fail('内嵌规则不能联网'));
    expect(result.expected, 'replaceRule');
    expect(() => ruleSubscriptionTarget(body, 0), throwsFormatException);
    final rows = await replacementImportRows(jsonDecode(result.data));
    expect(rows[0], {
      'id': 731526, 'name': '排版回放526', 'pattern': '甲', 'replacement': '乙',
      'isEnabled': false, 'isRegex': false, 'scope': '山河', 'scopeTitle': false, 'scopeContent': true,
      'timeoutMillisecond': 3000, 'order': -9,
    });
    expect(rows[1], modern);
    expect(replacementImportRow({...legacy, 'pattern': '', 'name': '不用'}), rows.first);
    expect(legacy['id'], '731526');
  });

  test('混合数组只过滤不合法的正则，旧格式缺少开关按禁用和纯文本处理', () async {
    final items = await replacementImportRows([
      {'regex': '['}, {'regex': '[', 'isRegex': true}, {'pattern': '未结束|'}, {'pattern': r'正确\|'},
    ]);
    expect(items.map((r) => r['pattern']), ['[', r'正确\|']);
    expect(items.first['isEnabled'], isFalse);
    expect(items.first['isRegex'], isFalse);
    expect(items.first['id'], isNull);
    expect(replacementImportRow({'regex': '[', 'isRegex': true})['pattern'], '[');
    await expectLater(replacementImportRows([legacy, {'regex': '', 'id': 'private'}]), throwsFormatException);
  });

  testWidgets('混合预览默认只选新增，编辑旧规则后仍需手动选择并确认', (tester) async {
    final rows = (await tester.runAsync(() => replacementImportRows([legacy, {'id': 9, 'name': '新规则', 'pattern': '新'}])))!;
    (List<List<Map?>>, Map<String, bool>)? result;
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async {
        result = await Navigator.push<(List<List<Map?>>, Map<String, bool>)>(context, MaterialPageRoute(
          builder: (_) => ImportRowsPanel(kind: 'replaceRule', options: const {}, rows: rows,
            previous: const {'731526': {'id': 731526, 'name': '本地规则', 'pattern': '本地'}}),
        ));
      }, child: const Text('开始'),
    )))));
    await tap(find.text('开始'));
    expect(find.text('全选（1/2）'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    await tap(find.text('打开').first);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, contains('"isEnabled": false'));
    await tester.enterText(find.byType(TextField), jsonEncode({...legacy, 'replaceSummary': '改后'}));
    await tap(find.byTooltip('保存'));
    expect(result, isNull);
    expect(find.text('全选（1/2）'), findsOneWidget);
    await tap(find.text('改后'));
    await tap(find.text('新规则'));
    await tap(find.text('确认'));
    final pair = result!.$1.single;
    expect(pair.first!['name'], '本地规则');
    expect(pair.last!['name'], '改后');
    expect(pair.last!['isEnabled'], isFalse);
    expect(pair.last!['scope'], '山河');
    expect(pair.last!['order'], -9);
  });

  test('旧规则入库保留禁用、排序、适用范围，用户确认前本地更改导致整批回滚', () async {
    final root = await Directory.systemTemp.createTemp('fr-legacy-rule-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final imported = replacementImportRow(legacy);
    await db.importRules('replaceRule', [imported]);
    final base = (await db.replacements()).single;
    expect(base, imported);
    final changed = replacementImportRow({...legacy, 'serialNumber': 5, 'enable': true});
    await db.reviewRules('replaceRule', [[base, changed]]);
    final saved = (await db.replacements()).single;
    expect(saved, changed);
    await expectLater(db.reviewRules('replaceRule', [
      [null, {'name': '第一条', 'pattern': '增加'}],
      [base, {...imported, 'pattern': '过期'}],
    ]), throwsFormatException);
    expect(await db.replacements(), [changed]);
    await db.reviewRules('replaceRule', [[saved, imported]]);
    expect((await db.replacements()).single, imported);
    await db.importRules('replaceRule', [{'regex': '[', 'replaceSummary': '默认禁用'}]);
    final defaultRule = (await db.replacements()).singleWhere((row) => row['name'] == '默认禁用');
    expect(defaultRule['pattern'], '[');
    expect(defaultRule['isEnabled'], isFalse);
    expect(defaultRule['isRegex'], isFalse);
  });
}
