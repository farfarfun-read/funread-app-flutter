import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/rule_subscriptions.dart';

import 'store.dart';
import 'package:funread_app_flutter/api.dart';

void main() {
  test('订阅支持三种内嵌配置及书源和订阅源导入链接，保留类型、参数和下载前后的版本核对', () async {
    final calls = <String>[];
    Future<String> fetch(String url) async {
      calls.add(url);
      return '[]';
    }
    const samples = [
      ('bookSource', {'bookSourceName': '书库', 'bookSourceUrl': 'https://book.invalid'}),
      ('rssSource', {'sourceName': '资讯', 'sourceUrl': 'https://rss.invalid'}),
      ('replaceRule', {'name': '替换', 'pattern': 'ab', 'replacement': 'cd'}),
    ];
    for (final (type, sample) in samples.indexed) {
      Future<({String data, String expected})> read(String url) async {
        final row = {'id': 1, 'name': '回放', 'url': url, 'type': type};
        return readRuleSubscription(row, () async => [row], fetch);
      }
      final inline = jsonEncode(sample.$2);
      expect(await read('  $inline '), (data: inline, expected: sample.$1));
      expect(await read('[$inline]'), (data: '[$inline]', expected: sample.$1));
      if (type == 2) continue;
      const address = 'https://fixture.invalid/test?q=1%2B2&p=3#requestWithoutUA';
      const list = '{"sourceUrls":["https://a.invalid","https://b.invalid"]}';
      expect(await read(list), (data: list, expected: sample.$1));
      for (final scheme in ['funread', 'legado', 'yuedu']) {
        String link(String target) => Uri(
          scheme: scheme, host: 'source', path: '/${sample.$1}', queryParameters: {'src': target},
        ).toString();
        final before = calls.length;
        expect(await read(link(inline)), (data: inline, expected: sample.$1));
        expect(calls, hasLength(before));
        expect(await read(link(address)), (data: '[]', expected: sample.$1));
        expect(calls.last, address);
      }
    }
    expect(calls, hasLength(6));
  });

  test('包装链接显示实际下载域名，取消或确认期间订阅变动均不下载，下载失败不回显私有参数', () async {
    const row = {'id': 4, 'name': '书库', 'type': 0,
      'url': 'legado://source/bookSource?src=https%3A%2F%2Fbook.invalid%2Flist%3Ftoken%3Dsecret'};
    var current = <Map>[row];
    var requests = 0;
    Future<void> read(bool allow, {bool remove = false}) async {
      await readRuleSubscription(row, () async => current, (url) async {
        requests++;
        throw FormatException(url);
      }, confirmLink: (origin) async {
        expect(origin, 'https://book.invalid');
        if (remove) current = [];
        return allow;
      });
    }
    await expectLater(read(false), throwsFormatException);
    await expectLater(read(true, remove: true), throwsFormatException);
    expect(requests, 0);
    current = [row];
    await expectLater(read(true), throwsA(isA<FormatException>().having((e) => e.message, 'message', '下载规则订阅失败')));
    expect(requests, 1);
  });

  test('拒绝混合订阅、无效协议、凭据和重复 src 参数，不下载也不回显内容', () async {
    for (final address in [
      'file:///secret', 'https://user:secret@host.invalid', 'content://secret',
      'yuedu://import/rssSource?src=https://secret.invalid', 'legado://import/readConfig?src=https://secret.invalid',
      'funread://source/bookSource?src=https://a.invalid&src=https://secret.invalid',
      '{"bookSourceName":"secret"', '{"sourceUrls":["file:///secret"]}',
      '[{"bookSourceName":"书","bookSourceUrl":"a"},{"sourceName":"secret","sourceUrl":"b"}]',
    ]) {
      final row = {'id': 1, 'name': '书库', 'url': address, 'type': 0};
      await expectLater(
        readRuleSubscription(row, () async => [row], (_) async => fail('无效地址不应发起请求')),
        throwsA(isA<FormatException>().having((e) => e.toString(), 'message', isNot(contains('secret')))),
      );
    }
  });

  test('订阅编辑、删除校验快照，重复地址提示现有名称，移除订阅不影响已导入来源', () async {
    final directory = await Directory.systemTemp.createTemp('rule-subs-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await Library.open(directory.path, 'zh_CN');
    addTearDown(db.close);
    const row = {'bookSourceName': '书库', 'bookSourceUrl': 'https://book.invalid'};
    await db.importSources(false, false, [row]);
    final inline = jsonEncode(row);
    await db.saveSubscription(null, '内嵌', inline, 0);
    final original = (await db.rules('ruleSubs')).single;
    await expectLater(db.saveSubscription(null, '重复', inline, 0, duplicate: '此 URL 已订阅'),
        throwsA(predicate((e) => e.toString().contains('此 URL 已订阅(内嵌)'))));
    await db.saveSubscription(original, '新名', inline, 0);
    await expectLater(db.deleteSubscription(original), throwsFormatException);
    final renamed = (await db.rules('ruleSubs')).single;
    expect(renamed['name'], '新名');
    await db.deleteSubscription(renamed);
    expect(await db.rules('ruleSubs'), isEmpty);
    expect((await db.source(false, row['bookSourceUrl']!))['bookSourceName'], '书库');
  });

  testWidgets('空订阅说明使用系统次要文字和原版的 14sp 字号、20dp 行距', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const message = '添加大佬们提供的规则导入地址\n添加后点击可导入规则';
    for (final night in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(night),
        home: AppLabels(labels: const {'rule_sub_empty_msg': message}, child: RuleSubscriptionsScreen(
          colors: {'background': night ? 0xff191919 : 0xfff6f7fb, 'primary': 0xff283593,
            'accent': 0xff105ffa, 'text': night ? 0xffeeeeee : 0xff212121, 'secondary': 0xff737373},
          load: () async => [], changes: const Stream.empty(),
          open: (_) async {}, delete: (_) async {}, move: (_, _, _) async {}, save: (_, _, _, _) async {},
        )),
      ));
      await tester.pumpAndSettle();
      final label = find.text(message);
      final style = tester.widget<Text>(label).style!;
      expect(style.fontSize, 14);
      expect(style.color, night ? Colors.white70 : Colors.black54);
      expect(tester.getSize(label), const Size(196, 40));
      expect(tester.getCenter(label).dx, 160);
    }
  });

  testWidgets('320dp 放大字体的订阅标签与编辑菜单沿用八种语言的 rule_type 数组，始终保留网址', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (locale, labels) in [
      ('en', ['BookSource', 'RssSource', 'ReplaceRule']),
      ('ja', ['BookSource', 'RssSource', 'ReplaceRule']),
      ('es', ['FuenteLibro', 'FuenteRSS', 'SustituirRegla']),
      ('pt', ['FonteLivro', 'FonteRSS', 'SubstituirRegra']),
      ('vi', ['Nguồn sách', 'Nguồn RSS', 'Quy tắc thay thế']),
      ('zh', ['书源', '订阅源', '替换规则']),
      ('zh_TW', ['書源', '訂閱源', '取代規則']),
      ('zh_HK', ['書源', '訂閲源', '替換規則']),
    ]) {
      final strings = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(locale),
        home: AppLabels(labels: strings, child: RuleSubscriptionsScreen(
          colors: const {'background': 0xffffffff, 'primary': 0xff283593, 'accent': 0xff222222,
            'text': 0xff212121, 'secondary': 0xff737373},
          load: () async => [
            for (var i = 0; i < 3; i++) {'id': i, 'type': i, 'name': 'name$i', 'url': 'https://site.invalid/$i'},
          ],
          changes: const Stream.empty(),
          open: (_) async {}, delete: (_) async {}, move: (_, _, _) async {}, save: (_, _, _, _) async {},
        )),
      ));
      await tester.pumpAndSettle();
      for (final (index, label) in labels.indexed) {
        expect(find.text(label), findsOneWidget);
        final url = find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == 'https://site.invalid/$index');
        expect(tester.getSize(url).width, greaterThanOrEqualTo(48), reason: locale);
        expect(tester.getRect(url).left, greaterThan(tester.getRect(find.text(label)).right));
      }
      expect(tester.takeException(), isNull, reason: locale);
      await tester.tap(find.byTooltip(strings['add']));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<int>));
      await tester.pumpAndSettle();
      for (final label in labels) {
        expect(find.widgetWithText(PopupMenuItem<int>, label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('订阅编辑器使用原版两行输入区，切换焦点时保留网址与基线', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const row = {'id': 731526, 'name': '731526', 'type': 2, 'url': 'https://a.test'};
    await tester.pumpWidget(MaterialApp(home: RuleSubscriptionsScreen(
      colors: const {'background': 0xfff6f7fb, 'primary': 0xff283593, 'accent': 0xff105ffa,
        'text': 0xff212121, 'secondary': 0xff737373},
      load: () async => [row], changes: const Stream.empty(),
      open: (_) async {}, delete: (_) async {}, move: (_, _, _) async {}, save: (_, _, _, _) async {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    final editors = find.byType(EditableText);
    final first = tester.getRect(fields.first);
    final last = tester.getRect(fields.last);
    expect(first.left, 28);
    expect(first.right, 292);
    expect(first.height, 57);
    expect(last, first.translate(0, 57));
    final address = tester.getRect(editors.last);
    expect(address.top - tester.getRect(editors.first).top, 57);
    for (final field in [fields.first, fields.last]) {
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.getRect(editors.last), address);
      expect(tester.widget<EditableText>(editors.last).controller.text, row['url']);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('订阅行使用页面内的正文字体和主题色，等待和预览不挤压网址', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const url = 'http://10.0.2.2:12345/rules';
    for (final night in [false, true]) {
      final pending = Completer<void>();
      final colors = {
        'background': night ? 0xff191919 : 0xfff6f7fb, 'primary': 0xff283593,
        'accent': night ? 0xffffdd00 : 0xff105ffa, 'text': night ? 0xffeeeeee : 0xff212121,
        'secondary': night ? 0xffbdbdbd : 0xff737373,
      };
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(night),
        home: RuleSubscriptionsScreen(
          colors: colors, changes: const Stream.empty(),
          load: () async => [{'id': 731526, 'type': 2, 'name': '731526', 'url': url}],
          open: (_) async {
            await pending.future;
            await showDialog<void>(
              context: tester.element(find.byType(ReorderableListView)),
              builder: (_) => const AlertDialog(title: Text('预览')),
            );
          },
          delete: (_) async {}, move: (_, _, _) async {}, save: (_, _, _, _) async {},
        ),
      ));
      await tester.pumpAndSettle();
      final address = find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == url);
      final text = tester.widget<Text>(address);
      final style = text.style!;
      final normal = DefaultTextStyle.of(tester.element(address)).style;
      expect(style.fontSize, 12);
      expect(style.fontFamily, normal.fontFamily);
      expect(style.fontWeight, normal.fontWeight);
      expect(style.decoration?.contains(TextDecoration.underline), isNot(true));
      expect(style.color, Color(night ? 0xb3ffffff : 0xa6000000));
      expect(tester.widget<Text>(find.text('731526')).style!.color, Color(night ? 0xffffffff : 0xde000000));
      expect(tester.widget<Text>(find.text('替换规则')).style!.color, night ? Colors.black : Colors.white);
      final bounds = tester.getRect(address);
      await tester.tap(find.text('731526'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getRect(address), bounds);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('预览'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.getRect(address), bounds);
      expect(tester.widget<Text>(address).data, text.data);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getRect(address), bounds);
    }
  });

  testWidgets('subscription import, edit, add, reorder and delete use stable ids', (tester) async {
    final changes = StreamController<Set<String>>.broadcast();
    addTearDown(changes.close);
    final actions = <MethodCall>[];
    var reject = true;
    final rows = [
      {'id': 9000000000, 'name': 'Novels', 'type': 0, 'url': 'https://example.invalid/1'},
      {'id': 12, 'name': 'News', 'type': 1, 'url': 'https://example.invalid/2'},
    ];
    int store() => testStore('ruleSubs', [
      for (final (index, row) in rows.indexed) [row['id'], row['name'], row['url'], row['type'], index, false, 0],
    ]);
    var handle = store();
    Future<void> waitForOrder() async {
      // Flush the optimistic move before comparing it to the persisted order.
      await tester.pump();
      bool ready() {
        final a = find.text(rows.first['name'] as String), b = find.text(rows.last['name'] as String);
        return a.evaluate().isNotEmpty &&
            b.evaluate().isNotEmpty &&
            tester.getTopLeft(a).dy < tester.getTopLeft(b).dy;
      }

      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: RuleSubscriptionsScreen(
          colors: const {
            'background': 0xffffffff,
            'primary': 0xff000000,
            'accent': 0xff444444,
            'text': 0xff222222,
            'secondary': 0xff666666,
          },
          load: () async => storedRows((handle, 'ruleSubs')),
          changes: changes.stream,
          open: (row) async => actions.add(MethodCall('open', {'id': row['id'], 'before': row})),
          delete: (row) async => actions.add(MethodCall('delete', {'id': row['id'], 'before': row})),
          move: (order, id, target) async =>
              actions.add(MethodCall('move', {'order': order, 'id': id, 'target': target})),
          save: (row, name, url, type) async {
            actions.add(
              MethodCall('save', {'id': row?['id'], 'before': ?row, 'name': name, 'url': url, 'type': type}),
            );
            if (reject) throw const FormatException('Already exists');
          },
        ),
      ),
    );
    await waitForOrder();
    expect(tester.getTopLeft(find.text('News')).dy - tester.getTopLeft(find.text('Novels')).dy, 77);
    expect(find.byWidgetPredicate((item) => item is ImageIcon &&
        item.image == const AssetImage('assets/navigation/edit.png')), findsNWidgets(2));
    await tester.tap(find.text('News'));
    await tester.pump();
    expect(actions.single.method, 'open');
    expect(actions.single.arguments, {'id': 12, 'before': rows.last});
    await tester.tap(find.byTooltip('编辑').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '雪😀');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('Already exists'), findsOneWidget);
    expect(find.text('雪😀'), findsOneWidget);
    reject = false;
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(actions.last.arguments, {
      'id': 9000000000,
      'before': rows.first,
      'type': 0,
      'name': '雪😀',
      'url': rows.first['url'],
    });
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    final type = find.widgetWithText(PopupMenuButton<int>, '书源');
    await tester.tap(type);
    await tester.pumpAndSettle();
    final barriers = tester.widgetList<ModalBarrier>(find.byType(ModalBarrier, skipOffstage: false));
    expect(barriers.where((barrier) => barrier.color == const Color(0x99000000)), hasLength(1));
    expect(find.byType(PopupMenuItem<int>), findsNWidgets(3));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(actions.last.arguments['name'], '雪😀');
    await tester.tap(type);
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换规则').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'local');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(actions.last.arguments, {'id': null, 'type': 2, 'name': '', 'url': 'local'});
    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderStart!(0);
    final before = actions.length;
    rows.insert(0, rows.removeLast());
    handle = store();
    changes.add({'ruleSubs'});
    await waitForOrder();
    list.onReorderItem!(0, 1);
    expect(actions.length, before);
    rows.insert(0, rows.removeLast());
    handle = store();
    changes.add({'ruleSubs'});
    await waitForOrder();
    list.onReorderStart!(0);
    list.onReorderItem!(0, 1);
    await waitForOrder();
    expect(actions.last.method, 'move');
    expect(actions.last.arguments, {
      'id': 9000000000,
      'target': 12,
      'order': [9000000000, 12],
    });
    await tester.tap(find.byTooltip('更多').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'delete');
    expect(actions.last.arguments, {'id': 12, 'before': rows.last});
  });
}
