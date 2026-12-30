import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/check_source.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/transfers.dart';

class _CheckLibrary extends Fake implements Library {
  final rows = <Map>[
    for (final name in ['甲', '乙']) {
      'bookSourceUrl': 'https://$name.invalid', 'bookSourceName': name, 'enabled': 1,
      'lastUpdateTime': 42, 'respondTime': 1000000,
    },
  ];
  final waiting = Completer<void>();
  final events = StreamController<Set<String>>.broadcast();
  Completer<void>? writing;
  final saved = <String>[];
  final requested = <String>[];

  @override
  String checkKeyword = '我的';
  @override
  Map<String, dynamic> checkOptions = sourceChecks({'discover': false});
  @override
  Stream<Set<String>> get changes => events.stream;
  @override
  int sourceWorkers(int count) => 1;
  @override
  Future<List<Map>> allSources(bool rss) async => rows;
  @override
  Future<Map> source(bool rss, String key) async {
    requested.add(key);
    if (key == rows.last['bookSourceUrl']) await waiting.future;
    return rows.singleWhere((row) => row['bookSourceUrl'] == key);
  }
  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async => row;
  @override
  Future<Map> recordSourceCheck(Map original, int elapsed, Duration timeout, Map options, List<String> issues) async {
    if (issues.single != '搜索链接规则为空') throw StateError('校验分类不一致');
    await writing?.future;
    final updated = {...original, 'bookSourceGroup': issues.single, 'respondTime': elapsed};
    rows[rows.indexOf(original)] = updated;
    saved.add(original['bookSourceName']);
    return updated;
  }
}

void main() {
  testWidgets('校验中退出管理页继续执行，重新进入显示同批进度，关闭页面后完成剩余项', (tester) async {
    final db = _CheckLibrary();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LibrarySources(
        library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {},
        colors: const {'text': 0xff111111, 'primary': 0xff223344, 'background': 0xffffffff, 'accent': 0xff105ffa},
      ))), child: const Text('管理'),
    )))));
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tap(find.text('管理'));
    await tap(find.text('全选（0/2）'));
    await tap(find.byTooltip('批量操作'));
    await tap(find.text('校验所选'));
    await tap(find.text('确认'));
    expect(db.saved, ['甲']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(SourceCheckBatch.forLibrary(db).running, isTrue);
    await tap(find.text('管理'));
    expect(find.textContaining('甲      进度 1/2'), findsOneWidget);
    expect(find.textContaining('校验成功'), findsOneWidget);
    expect(find.text('待校验'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    db.waiting.complete();
    await tester.pumpAndSettle();
    expect(db.saved, ['甲', '乙']);
    await tap(find.text('管理'));
    expect(find.textContaining('进度'), findsNothing);
    expect(find.textContaining('校验成功'), findsNWidgets(2));
    expect(find.text('全选（0/2）'), findsOneWidget);
  });

  testWidgets('通知仅显示书源名与进度，过期通知不能取消新校验，服务中止立即停止后续写入', (tester) async {
    final db = _CheckLibrary()..checkKeyword = 'private-keyword';
    final notifications = <String?>[];
    final actions = <TransferAction>[];
    final transfers = Transfers((label, action) async {
      notifications.add(label);
      if (action != null) actions.add(action);
    });
    var opened = 0;
    final batch = SourceCheckBatch(db, transfers: transfers);
    final old = batch.start(db.rows.toList(), open: () => opened++);
    await tester.pump();
    await batch.start(db.rows.toList());
    expect(notifications.single, '      进度 0/2');
    final first = actions.single;
    expect(first.title, '校验书源');
    expect(first.cancelLabel, '取消');
    await tester.pump(const Duration(milliseconds: 300));
    expect(notifications.last, '甲      进度 1/2');
    transfers.dispatch(first.id, cancel: false);
    expect(opened, 1);
    transfers.dispatch(first.id, cancel: true);
    expect(batch.running, isFalse);
    expect(batch.message(db.rows.last), '校验已取消');
    await tester.pump();
    expect(notifications.last, isNull);
    expect(transfers.serviceState['locks'], 'none');

    final next = batch.start([db.rows.last]);
    await tester.pump();
    expect(actions.last.id, isNot(first.id));
    transfers.dispatch(first.id, cancel: true);
    first.cancel();
    first.open!();
    expect(opened, 1);
    expect(batch.running, isTrue);
    await transfers.expire(() async => false);
    expect(batch.running, isFalse);
    expect(batch.message(db.rows.last), '后台校验服务已停止');
    db.waiting.complete();
    await Future.wait([old, next]);
    expect(db.saved, ['甲']);
    await batch.start([db.rows.last]);
    expect(db.saved, ['甲', '乙']);
    await tester.pump();
    expect(notifications.last, isNull);
  });

  testWidgets('更新通知失败继续完成本批，隐藏含链接的书源名，下一批重新申请后台服务', (tester) async {
    final db = _CheckLibrary();
    db.rows.first['bookSourceName'] = 'https://example.invalid/?token=secret';
    final labels = <String?>[];
    final transfers = Transfers((label, _) async {
      labels.add(label);
      if (label?.contains('1/2') == true) throw const FormatException('通知失败');
    });
    final batch = SourceCheckBatch(db, transfers: transfers);
    final job = batch.start(db.rows.toList());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(labels.last, '      进度 1/2');
    expect(batch.foregroundOnly, isTrue);
    db.waiting.complete();
    await job;
    await tester.pump();
    expect(db.saved, hasLength(2));
    expect(labels.last, isNull);
    expect(transfers.serviceState['locks'], 'none');
    await batch.start([db.rows.last]);
    await tester.pump();
    expect(batch.foregroundOnly, isFalse);
    expect(labels, contains('      进度 0/1'));
  });

  testWidgets('等待通知授权时取消不会发出请求，拒绝授权仍可在前台校验', (tester) async {
    final db = _CheckLibrary();
    final permission = Completer<void>();
    var denied = false;
    final transfers = Transfers((label, _) async {
      if (label == null) return;
      if (denied) throw const FormatException('通知已拒绝');
      await permission.future;
    });
    final batch = SourceCheckBatch(db, transfers: transfers);
    final first = batch.start(db.rows);
    await tester.pump();
    batch.cancel();
    permission.complete();
    await first;
    await tester.pump();
    expect(db.requested, isEmpty);
    expect(transfers.serviceState['locks'], 'none');
    denied = true;
    final second = batch.start(db.rows.toList());
    await tester.pump();
    expect(batch.foregroundOnly, isTrue);
    expect(db.saved, ['甲']);
    expect(transfers.serviceState['locks'], 'none');
    db.waiting.complete();
    await second;
    expect(db.saved, ['甲', '乙']);
  });

  testWidgets('恢复备份或关闭书库丢弃旧进度，未完成的校验不会写入新书库', (tester) async {
    final db = _CheckLibrary();
    final batch = SourceCheckBatch.forLibrary(db);
    final checking = batch.start(db.rows.toList());
    await tester.pump();
    expect(batch.message(db.rows.first), contains('校验成功'));
    expect(batch.message({...db.rows.first, 'lastUpdateTime': 43}), isNull);
    expect(SourceCheckBatch.forLibrary(_CheckLibrary()).running, isFalse);
    await stopSourceChecks(db);
    expect(batch.running, isFalse);
    expect(batch.message(db.rows.first), isNull);
    db.waiting.complete();
    await checking;
    expect(db.saved, ['甲']);
  });

  testWidgets('替换书库前等待已送交数据库的写入，取消后不再开始下一项', (tester) async {
    final db = _CheckLibrary()..writing = Completer<void>();
    final batch = SourceCheckBatch.forLibrary(db);
    final job = batch.start(db.rows.toList());
    await tester.pump();
    var safeToRestore = false;
    final stopped = stopSourceChecks(db).then((_) => safeToRestore = true);
    await tester.pump();
    expect(batch.running, isFalse);
    expect(safeToRestore, isFalse);
    db.writing!.complete();
    await stopped;
    await job;
    expect(safeToRestore, isTrue);
    expect(db.saved, ['甲']);
    expect(db.requested, [db.rows.first['bookSourceUrl']]);
  });

  testWidgets('书库关闭后停止校验和等待中的书源读取', (tester) async {
    final db = _CheckLibrary();
    final batch = SourceCheckBatch.forLibrary(db);
    final job = batch.start(db.rows.toList());
    await tester.pump();
    await db.events.close();
    expect(batch.running, isFalse);
    expect(batch.message(db.rows.last), '书库已关闭');
    db.waiting.complete();
    await job;
    expect(db.saved, ['甲']);
  });

  testWidgets('校验完成按所有已存分组查失效，保留隐藏勾选且不覆盖用户筛选', (tester) async {
    final db = _CheckLibrary();
    db.rows.last['bookSourceGroup'] = '暂存,发现失效';
    await tester.pumpWidget(MaterialApp(home: LibrarySources(
      library: db, manage: true, read: (_) async {}, importJson: (_, {expected}) async {},
      colors: const {'text': 0xff111111, 'primary': 0xff223344, 'background': 0xffffffff, 'accent': 0xff105ffa},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    final batch = SourceCheckBatch.forLibrary(db);
    final pending = batch.start([db.rows.last]);
    await tester.pump();
    batch.cancel();
    db.waiting.complete();
    await pending;
    await tester.pumpAndSettle();
    expect(find.text('全选（1/2）'), findsOneWidget);
    final field = find.byType(TextField);
    String query() => tester.widget<TextField>(field).controller!.text;
    expect(query(), '');
    await batch.start([db.rows.first]);
    await tester.pumpAndSettle();
    expect(query(), '失效');
    expect(find.text('乙 (暂存,发现失效)'), findsOneWidget);
    expect(find.text('全选（0/1）'), findsOneWidget);
    await tester.enterText(field, '甲');
    await tester.pumpAndSettle();
    await batch.start([db.rows.first]);
    await tester.pumpAndSettle();
    expect(query(), '甲');
    expect(find.text('取消全选（1/1）'), findsOneWidget);
  });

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
