import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/check_source.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_sources.dart';

class _CheckLibrary extends Fake implements Library {
  final rows = <Map>[
    for (final name in ['甲', '乙']) {
      'bookSourceUrl': 'https://$name.invalid', 'bookSourceName': name, 'enabled': 1,
      'lastUpdateTime': 42, 'respondTime': 1000000,
    },
  ];
  final waiting = Completer<void>();
  final saved = <String>[];

  @override
  String checkKeyword = '我的';
  @override
  Map<String, dynamic> checkOptions = sourceChecks({'discover': false});
  @override
  Stream<Set<String>> get changes => const Stream.empty();
  @override
  int sourceWorkers(int count) => 1;
  @override
  Future<List<Map>> allSources(bool rss) async => rows;
  @override
  Future<Map> source(bool rss, String key) async {
    if (key == rows.last['bookSourceUrl']) await waiting.future;
    return rows.singleWhere((row) => row['bookSourceUrl'] == key);
  }
  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async => row;
  @override
  Future<Map> recordSourceCheck(Map original, int elapsed, Duration timeout, Map options, List<String> issues) async {
    expect(issues, ['搜索链接规则为空']);
    final updated = {...original, 'bookSourceGroup': issues.single, 'respondTime': elapsed};
    rows[rows.indexOf(original)] = updated;
    saved.add(original['bookSourceName']);
    return updated;
  }
}

void main() {
  testWidgets('管理页校验显示进度，取消后跳过待校验项，保留已保存项并可复查', (tester) async {
    final db = _CheckLibrary();
    await tester.pumpWidget(MaterialApp(home: LibrarySources(
      library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {},
      colors: const {'text': 0xff111111, 'primary': 0xff223344, 'background': 0xffffffff, 'accent': 0xff105ffa},
    )));
    await tester.pumpAndSettle();
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    Future<void> start() async {
      await tap(find.byTooltip('批量操作'));
      await tap(find.text('校验所选'));
      await tap(find.text('确认'));
    }
    await tap(find.text('全选（0/2）'));
    await start();
    expect(find.textContaining('甲      进度 1/2'), findsOneWidget);
    expect(find.textContaining('校验成功'), findsOneWidget);
    expect(find.text('待校验'), findsOneWidget);
    await tap(find.text('取消'));
    db.waiting.complete();
    await tester.pumpAndSettle();
    expect(db.saved, ['甲']);
    expect(find.text('甲 (搜索链接规则为空)'), findsOneWidget);
    expect(find.text('校验已取消'), findsOneWidget);
    expect(find.text('取消全选（2/2）'), findsOneWidget);
    await start();
    expect(db.saved, ['甲', '甲', '乙']);
    expect(find.textContaining('校验成功'), findsNWidgets(2));
    expect(find.text('校验已取消'), findsNothing);
    expect(find.text('取消全选（2/2）'), findsOneWidget);
  });

  test('原版校验默认全选，恢复仅接受校验开关与有效超时，不持久化关键词', () {
    expect(sourceChecks(null), {'seconds': '180', for (final key in sourceCheckKeys) key: true});
    final options = portableSettings({'checkSource': {
      'seconds': '700', 'keyword': 'private', 'search': false, 'discover': false,
      'info': false, 'chapters': true, 'content': true,
    }});
    expect(options['checkSource'], {
      'seconds': '700', 'search': true, 'discover': false, 'info': false, 'chapters': false, 'content': false,
    });
    for (final invalid in [null, -1, 0, '0', '9999999999999999999', false]) {
      expect(sourceChecks({'seconds': invalid})['seconds'], '180');
    }
  });

  testWidgets('校验设置重新打开保留选择，无效超时留在当前窗口', (tester) async {
    final calls = <Map?>[];
    await tester.pumpWidget(MaterialApp(home: CheckSourcePanel(
      initial: const {'seconds': '700', 'info': false, 'search': false}, submit: calls.add,
    )));
    expect(find.text('700'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value),
        [false, true, false, false, false]);
    for (final value in ['', '0']) {
      await tester.enterText(find.byType(TextField), value);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField)).decoration!.errorText, isNotNull);
    }
    await tester.enterText(find.byType(TextField), '701');
    await tester.tap(find.text('确定'));
    expect(calls.single?['seconds'], '701');
  });

  testWidgets('校验关键词窗口允许调整设置，返回后保留输入，取消不提交', (tester) async {
    const colors = {'text': 0xff111111, 'primary': 0xff223344, 'background': 0xffffffff};
    final submitted = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        submitted.add(await sourceCheckKeyword(context, colors, '我的', () => showDialog<void>(
          context: context, builder: (dialog) => Dialog(child: CheckSourcePanel(
            submit: (_) => Navigator.pop(dialog),
          )),
        )));
      }, child: const Text('开始校验')),
    ))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    await tap('开始校验');
    await tester.enterText(find.byType(TextField), '书名');
    await tap('校验设置');
    expect(find.text('180'), findsOneWidget);
    await tap('取消');
    expect(find.text('书名'), findsOneWidget);
    await tap('确认');
    expect(submitted, ['书名']);
    await tap('开始校验');
    await tap('取消');
    expect(submitted, ['书名', null]);
  });

  testWidgets('source validation keeps a search path and requires the chapter prerequisites', (tester) async {
    final calls = <Map?>[];
    await tester.binding.setSurfaceSize(const Size(288, 256));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: CheckSourcePanel(submit: calls.add)));
    await tester.pumpAndSettle();
    expect(find.text('180'), findsOneWidget);
    expect(calls, isEmpty);
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    List<bool> flags() => tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value!).toList();
    await tap('搜索');
    expect(flags(), [false, true, true, true, true]);
    await tap('发现');
    await tap('详情');
    expect(flags(), [true, false, false, false, false]);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).skip(3).every((c) => c.onChanged == null), isTrue);
    await tap('详情');
    await tap('目录');
    await tap('正文');
    await tap('目录');
    expect(flags(), [true, false, true, false, false]);
    await tester.enterText(find.byType(TextField), '3a7');
    await tap('确定');
    expect(calls.single, {
      'seconds': '37',
      'search': true,
      'discover': false,
      'info': true,
      'chapters': false,
      'content': false,
    });
    await tap('取消');
    expect(calls.last, isNull);
  });
}
