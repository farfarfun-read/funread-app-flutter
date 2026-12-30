import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/import_rows.dart';

void main() {
  testWidgets('字典覆盖时保留三项原位置，八种语言都能读到来源和覆盖提醒', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const rows = [{'name': '甲'}, {'name': '乙'}, {'name': '丙'}];
    for (final locale in ['zh', 'zh_TW', 'zh_HK', 'en', 'ja', 'es', 'pt', 'vi']) {
      final labels = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(locale), theme: ThemeData(useMaterial3: false),
        home: AppLabels(labels: labels, child: ImportRowsPanel(
          kind: 'dictRule', options: const {}, previous: {for (final row in rows) row['name']!: row}, rows: rows,
        )),
      ));
      final first = find.text('甲');
      final before = tester.getCenter(first);
      final all = (labels['select_all_count'] as String).replaceAll(r'%1$d', '0').replaceAll(r'%2$d', '3');
      await tester.tap(find.text(all));
      await tester.pumpAndSettle();
      final warning = find.text(labels['import_overwrite'].replaceFirst('%d', '3'));
      expect(warning.hitTestable(), findsOneWidget, reason: locale);
      expect(tester.renderObject<RenderParagraph>(warning).didExceedMaxLines, isFalse, reason: locale);
      expect(tester.getBottomLeft(warning).dy, lessThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy));
      expect(tester.getCenter(first), before, reason: locale);
      expect(tester.takeException(), isNull, reason: locale);
    }
  });

  testWidgets('替换规则预览只显示名称和分组，空名称不会回显查找表达式，编辑时可沿用默认空名', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'replaceRule', previous: {}, options: {}, rows: [
        {'id': 1, 'name': '', 'pattern': 'first-secret', 'group': '古籍'},
        {'id': 2, 'pattern': 'second-secret'},
      ],
    )));
    expect(find.textContaining('secret'), findsNothing);
    expect(find.text('(古籍)'), findsOneWidget);
    expect(find.text('取消全选（2/2）'), findsOneWidget);
    await tester.tap(find.text('打开').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '{"id":2,"pattern":"second-secret","group":"排版"}');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('(排版)'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
  });

  testWidgets('320dp 放大字体时八种语言的导入计数和确认按钮都可操作', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final locale in ['zh', 'zh_TW', 'zh_HK', 'en', 'ja', 'es', 'pt', 'vi']) {
      final Map<String, dynamic> labels = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(locale),
        home: AppLabels(labels: labels, child: MediaQuery(
          data: const MediaQueryData(size: Size(320, 600), textScaler: TextScaler.linear(1.4)),
          child: const ImportRowsPanel(kind: 'replaceRule', previous: {}, options: {},
              rows: [{'name': '书籍', 'pattern': '甲'}]),
        )),
      ));
      await tester.pumpAndSettle();
      final all = (labels['select_cancel_count'] as String).replaceAll(r'%1$d', '1').replaceAll(r'%2$d', '1');
      expect(tester.takeException(), isNull, reason: locale);
      expect(find.text(all).hitTestable(), findsOneWidget, reason: locale);
      expect(find.text(labels['ok']).hitTestable(), findsOneWidget, reason: locale);
      expect(find.text(labels['cancel']).hitTestable(), findsOneWidget, reason: locale);
      expect(find.byType(Checkbox).hitTestable(), findsOneWidget, reason: locale);
      await tester.tap(find.text(all));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    }
  });

  testWidgets('中文 320dp 导入预览保持原版标题、菜单和分组输入框的位置', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh', 'CN'), supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(useMaterial3: false,
          popupMenuTheme: const PopupMenuThemeData(color: Color(0xfff6f7fb))),
      home: const ImportRowsPanel(
        kind: 'bookSource', options: {}, previous: {},
        rows: [{'bookSourceUrl': 'https://example.test', 'bookSourceName': '书库'}],
      ),
    ));
    await tester.pumpAndSettle();
    double? size(String label) => tester.widget<RichText>(
        find.descendant(of: find.text(label), matching: find.byType(RichText))).text.style?.fontSize;
    expect(tester.getRect(find.byType(AppBar)), const Rect.fromLTWH(16, 241, 288, 56));
    expect(tester.widget<Dialog>(find.byType(Dialog)).backgroundColor, const Color(0xfff6f7fb));
    final shape = tester.widget<Dialog>(find.byType(Dialog)).shape as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(2));
    expect(size('导入书源'), 20);
    expect(size('自定义源分组'), 14);
    expect(tester.getCenter(find.text('自定义源分组')).dx, 210);
    expect(tester.getCenter(find.byIcon(Icons.more_vert)).dx, 282);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    final checks = find.byIcon(Icons.check_box_outline_blank);
    expect(checks, findsNWidgets(3));
    for (var index = 0; index < 3; index++) {
      expect(tester.getCenter(checks.at(index)), Offset(272, 413 + 48.0 * index));
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义源分组'));
    await tester.pumpAndSettle();
    expect(size('输入自定义源分组名称'), 20);
    final field = tester.getRect(find.byType(TextFormField));
    expect(field.bottom - tester.getCenter(find.text('分组名称')).dy, inInclusiveRange(10, 21));
    await tester.enterText(find.byType(TextFormField), '甲');
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('分组名称')).dy, lessThan(tester.getCenter(find.text('甲')).dy));
  });

  testWidgets('替换规则没有更多菜单，分组按钮保留末尾边距和完整标题', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: const ImportRowsPanel(
      kind: 'replaceRule', options: {}, previous: {}, rows: [{'name': '排版', 'pattern': 'a'}],
    )));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(tester.getCenter(find.text('自定义源分组')).dx, 250);
    expect(tester.getTopLeft(find.text('导入替换规则')).dx, 32);
    await tester.tap(find.text('自定义源分组'));
    await tester.pumpAndSettle();
    final no = find.descendant(of: find.byType(AlertDialog), matching: find.text('否'));
    await tester.tap(no);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final (kind, group) in [('bookSource', 'bookSourceGroup'), ('rssSource', 'sourceGroup'), ('replaceRule', 'group')]) {
    testWidgets('$kind 分组建议去重排序，按单词开头匹配，重开时清空输入且取消保留上次结果', (tester) async {
      await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
        kind: kind, options: const {}, previous: {'x': {group: 'Zoo；Alpha,Cat Alpha，Natalie;Alpha'}},
        rows: const [{'bookSourceUrl': 'a', 'sourceUrl': 'a', 'id': 1, 'bookSourceName': '甲', 'sourceName': '甲', 'name': '甲'}],
      )));
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }
      final field = find.byType(TextFormField);
      await tap(find.text('自定义源分组'));
      await tap(find.text('添加分组'));
      await tap(field);
      expect(find.text('Alpha'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Alpha')).dy, lessThan(tester.getTopLeft(find.text('Zoo')).dy));
      await tester.enterText(field, 'al');
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Cat Alpha'), findsOneWidget);
      expect(find.text('Natalie'), findsNothing);
      expect(find.text('Zoo'), findsNothing);
      await tap(find.text('Cat Alpha'));
      expect(tester.widget<TextFormField>(field).controller!.text, 'Cat Alpha');
      await tap(find.text('确定'));
      await tap(find.text('+【Cat Alpha】'));
      expect(tester.widget<TextFormField>(field).controller!.text, isEmpty);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(kind == 'replaceRule' ? '否' : '取消')));
      expect(find.text('+【Cat Alpha】'), findsOneWidget);
      await tap(find.text('+【Cat Alpha】'));
      await tap(find.text('确定'));
      expect(find.text('自定义源分组'), findsOneWidget);
    });
  }

  testWidgets('分组弹窗仅遮住预览，点外部取消后放弃输入并可再次选择', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'bookSource', options: {}, previous: {},
      rows: [{'bookSourceUrl': 'http://10.0.0.1/1', 'bookSourceName': '甲书源'}],
    )));
    final preview = tester.getRect(find.byType(AppBar));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('自定义源分组'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(AppBar)), preview);
      final field = find.byType(TextFormField);
      expect(tester.widget<TextFormField>(field).controller!.text, isEmpty);
      expect(ModalRoute.of(tester.element(field))!.barrierColor, Colors.transparent);
      await tester.enterText(field, '取消的分组');
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
    }
    await tester.tap(find.text('甲书源'));
    await tester.pumpAndSettle();
    expect(find.text('全选（0/1）'), findsOneWidget);
  });

  testWidgets('320dp 小屏导入三位数书源时，计数、取消和确认保持在同一行', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
      kind: 'bookSource', options: const {}, previous: const {},
      rows: [for (var i = 0; i < 264; i++) {'bookSourceUrl': 'http://10.0.0.1/$i', 'bookSourceName': '测试$i'}],
    )));
    final all = find.text('取消全选（264/264）');
    expect(tester.getCenter(all).dy, closeTo(tester.getCenter(find.text('确认')).dy, 1));
    expect(tester.getCenter(all).dy, closeTo(tester.getCenter(find.text('取消')).dy, 1));
    await tester.tap(all);
    await tester.pump();
    expect(find.text('全选（0/264）'), findsOneWidget);
  });

  testWidgets('rule IDs match numeric strings and overwrites require explicit selection', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'txtRule', options: {}, previous: {'42': {'id': '42', 'name': '旧'}},
      rows: [{'id': 42, 'name': '新', 'rule': 'A'}, {'name': '新增', 'rule': 'B'}],
    )));
    expect(find.text('全选（1/2）'), findsOneWidget);
    await tester.tap(find.text('新'));
    await tester.pump();
    expect(find.textContaining('将覆盖 1 项'), findsOneWidget);
  });

  testWidgets('字典和语音的简单占位符无需脚本提示，表达式与购买脚本保留提醒', (tester) async {
    for (final (kind, template, warn) in [
      ('dictRule', {'urlRule': 'http://10.0.2.2/?q={{key}}&p={{page}}'}, false),
      ('httpTts', {'url': 'https://voice.example/?s={{speakText}}&speed={{speakSpeed}}'}, false),
      ('dictRule', {'urlRule': 'https://example.org/?q={{key}}&p={{page+1}}'}, true),
      ('bookSource', {'ruleContent': {'payAction': 'true'}}, true),
    ]) {
      await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
        key: UniqueKey(), kind: kind, options: const {}, previous: const {},
        rows: [{'name': '测试', 'id': 42, 'bookSourceUrl': 'https://books.example', 'bookSourceName': '书库', ...template}],
      )));
      expect(find.text('请确认来源可信。'), warn ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('含脚本的新书源显示信任提示，不提示覆盖', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'bookSource', options: {}, previous: {},
      rows: [{'bookSourceName': '测试', 'bookSourceUrl': 'http://10.0.0.1', 'ruleSearch': {'name': '@js:result'}}],
    )));
    expect(find.text('请确认来源可信。'), findsOneWidget);
  });

  testWidgets('导入按旧版区分预选更新、手动覆盖和已有', (tester) async {
    for (final (kind, before, after, state, checked) in <(String, Map, Map, String, bool)>[
      ('httpTts', {'lastUpdateTime': 1}, {'lastUpdateTime': 2}, '更新', true),
      ('httpTts', {'lastUpdateTime': 2}, {'lastUpdateTime': 1}, '已有', false),
      ('replaceRule', {'pattern': '甲'}, {'pattern': '乙'}, '更新', false),
      ('replaceRule', {'isRegex': 1}, {'isRegex': true}, '已有', false),
      ('txtRule', {'rule': '甲'}, {'rule': '乙'}, '已有', false),
      ('dictRule', {'showRule': '甲'}, {'showRule': '乙'}, '已有', false),
      ('theme', {'primaryColor': '#111111'}, {'primaryColor': '#222222'}, '更新', true),
      ('theme', {'bottomBackground': '#ffffff'}, {'backgroundColor': '#ffffff'}, '已有', false),
    ]) {
      const base = {'name': '42', 'themeName': '42', 'id': 42, 'backgroundColor': '#ffffff'};
      await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
        key: UniqueKey(), kind: kind, options: const {}, previous: {'42': {...base, ...before}},
        rows: [{...base, ...after}],
      )));
      expect(find.text(state), findsOneWidget, reason: kind);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, checked, reason: kind);
      expect(find.textContaining('将覆盖 1 项'), checked ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('individual rules can be previewed and excluded without saving source options', (tester) async {
    (List<List<Map?>>, Map<String, bool>)? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async {
        result = await Navigator.push<(List<List<Map?>>, Map<String, bool>)>(context, MaterialPageRoute(
          builder: (_) => const ImportRowsPanel(kind: 'replaceRule', options: {}, previous: {},
            rows: [{'name': '甲', 'pattern': 'a'}, {'name': '乙', 'pattern': 'b'}]),
        ));
      }, child: const Text('开始'),
    )))));
    await tester.tap(find.text('开始'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('更多'), findsNothing);
    await tester.tap(find.text('打开').first);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, contains('pattern'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙'));
    await tester.pump();
    await tester.tap(find.text('自定义源分组'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.enterText(find.byType(TextFormField), '测试');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('【测试】'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result!.$1.single.last!['name'], '甲');
    expect(result!.$1.single.last!['group'], '测试');
  });

  testWidgets('用来源发布时间标记更新，缺少版本时只有语音使用当前时间', (tester) async {
    for (final (kind, key, name) in [
      ('bookSource', 'bookSourceUrl', 'bookSourceName'), ('rssSource', 'sourceUrl', 'sourceName'), ('httpTts', 'id', 'name'),
    ]) {
      final existing = {key: '42', name: '本地', 'lastUpdateTime': 1750000000000500};
      for (final time in ['43', 42, null]) {
        await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
          key: UniqueKey(), kind: kind, options: const {}, previous: {'42': existing}, versions: const {'42': 42},
          rows: [{key: '42', name: '来源', 'lastUpdateTime': time}],
        )));
        final update = time == '43' || (time == null && kind == 'httpTts');
        expect(find.text(update ? '更新' : '已有'), findsOneWidget, reason: '$kind $time');
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, update);
      }
      expect(existing['lastUpdateTime'], 1750000000000500);
    }
    await tester.pumpWidget(MaterialApp(home: ImportRowsPanel(
      key: UniqueKey(), kind: 'httpTts', options: const {},
      previous: const {'1': {'id': 1, 'name': '已有语音', 'lastUpdateTime': 1750000000001}},
      rows: const [{'id': 1, 'name': '旧导出', 'lastUpdateTime': 1750000000000500}],
    )));
    expect(find.text('已有'), findsOneWidget);
  });

  testWidgets('书源预览区分新旧版本，编辑保留草稿，只有手动选中才会覆盖', (tester) async {
    const base = {'bookSourceUrl': 'a', 'bookSourceName': '本地', 'lastUpdateTime': 10};
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'bookSource', previous: {'a': base}, options: {},
      rows: [base, {'bookSourceUrl': 'b', 'bookSourceName': '新来源'}],
    )));
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.getSize(find.byType(Scaffold)).height, lessThan(400));
    expect(find.text('已有'), findsOneWidget);
    expect(find.text('新增'), findsOneWidget);
    await tester.tap(find.text('打开').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '{"bookSourceUrl":"b","bookSourceName":"修改后"}');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(find.text('修改后'), findsOneWidget);
    expect(find.text('全选（1/2）'), findsOneWidget);
    expect(find.text('确认'), findsOneWidget);
  });

  testWidgets('预览编辑兼容旧书源，重新识别脚本且只在确认后提交转换结果', (tester) async {
    Map? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImportRowsPanel(
        kind: 'bookSource', previous: const {}, options: const {},
        rows: const [{'bookSourceUrl': 'https://old.invalid', 'bookSourceName': '原名'}],
        saveSources: (pairs) async { saved = pairs.single.last; },
      ))), child: const Text('预览'),
    )))));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    await tap(find.text('预览'));
    expect(find.text('请确认来源可信。'), findsNothing);
    await tap(find.text('打开'));
    await tester.enterText(find.byType(TextField),
        '{"bookSourceUrl":"https://old.invalid","bookSourceName":"旧书源","ruleSearchUrl":"q=searchKey&p=searchPage-1",'
        '"ruleSearchName":"@js:result","ruleBookContent":"article@text"}');
    await tap(find.byTooltip('保存'));
    expect(saved, isNull);
    expect(find.text('旧书源'), findsOneWidget);
    expect(find.text('请确认来源可信。'), findsOneWidget);
    await tap(find.text('确认'));
    expect(saved!['searchUrl'], 'q={{key}}&p={{page-1}}');
    expect(saved!['ruleSearch'], {'name': '@js:result'});
    expect(saved!['ruleContent'], {'content': 'article@text'});
    expect(saved!.containsKey('ruleSearchUrl'), isFalse);
  });

  testWidgets('书源和订阅源即时共享保留选项，取消或返回时不写入来源', (tester) async {
    final options = <String, bool>{};
    final changes = <(String, bool)>[];
    var imports = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Row(children: [
      for (final rss in [false, true])
        TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImportRowsPanel(
          kind: rss ? 'rssSource' : 'bookSource', previous: const {}, options: options,
          rows: rss ? const [{'sourceUrl': 'a', 'sourceName': '甲'}] : const [{'bookSourceUrl': 'b', 'bookSourceName': '乙'}],
          onOptionChanged: (key, value) {
            options[key] = value;
            changes.add((key, value));
          },
          saveSources: (_) async { imports++; },
        ))), child: Text(rss ? '订阅' : '书源')),
    ])))));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    await tap(find.text('书源'));
    for (final option in ['保留原名称', '保留分组', '保留启用状态']) {
      await tap(find.byTooltip('更多'));
      await tap(find.text(option));
    }
    expect(changes, [('importKeepName', true), ('importKeepGroup', true), ('importKeepEnable', true)]);
    await tap(find.text('取消'));
    await tap(find.text('订阅'));
    await tap(find.byTooltip('更多'));
    expect(find.byIcon(Icons.check_box), findsNWidgets(3));
    await tap(find.text('保留分组'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(find.text('书源'));
    await tap(find.byTooltip('更多'));
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    expect(changes.last, ('importKeepGroup', false));
    expect(changes, hasLength(4));
    expect(imports, 0);
  });

  testWidgets('编辑后更新预览名称和状态，批量选择沿用初始版本，提交时才保留原名', (tester) async {
    const base = {'bookSourceUrl': 'a', 'bookSourceName': '本地', 'lastUpdateTime': 1750000000000};
    Map? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImportRowsPanel(
        kind: 'bookSource', previous: const {'a': base}, versions: const {'a': 10}, options: const {'importKeepName': true},
        rows: const [{'bookSourceUrl': 'a', 'bookSourceName': '导入', 'lastUpdateTime': 5}],
        saveSources: (pairs) async {
          expect(pairs.single.first, base);
          saved = pairs.single.last;
        },
      ))), child: const Text('开始'),
    )))));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    await tap(find.text('开始'));
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('已有'), findsOneWidget);
    await tap(find.text('打开'));
    await tester.enterText(find.byType(TextField), '{"bookSourceUrl":"a","bookSourceName":"预览","lastUpdateTime":11}');
    await tap(find.byTooltip('保存'));
    expect(find.text('预览'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('全选（0/1）'), findsOneWidget);
    await tap(find.byTooltip('更多'));
    await tap(find.text('选中更新源'));
    expect(find.text('全选（0/1）'), findsOneWidget);
    await tap(find.text('预览'));
    await tap(find.text('确认'));
    expect(saved!['bookSourceName'], '本地');
    expect(saved!['lastUpdateTime'], 11);
  });

  testWidgets('编辑替换规则恢复现有内容后刷新更新标识和分组', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel(
      kind: 'replaceRule', previous: {'42': {'id': 42, 'name': '旧', 'pattern': '甲'}}, options: {},
      rows: [{'id': 42, 'name': '新', 'pattern': '乙'}],
    )));
    expect(find.text('更新'), findsOneWidget);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '{"id":42,"name":"新","pattern":"甲","group":"分组"}');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(find.text('新(分组)'), findsOneWidget);
    expect(find.text('已有'), findsOneWidget);
    expect(find.text('全选（0/1）'), findsOneWidget);
  });

  testWidgets('写入书源期间不能退出或重复提交，失败保留选择，重试成功后关闭', (tester) async {
    final pending = Completer<void>();
    var calls = 0;
    final submissions = <List<List<Map?>>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImportRowsPanel(
        kind: 'bookSource', previous: const {}, options: const {},
        rows: const [{'bookSourceUrl': 'a', 'bookSourceName': '甲'}, {'bookSourceUrl': 'b', 'bookSourceName': '乙'}],
        saveSources: (pairs) async {
          submissions.add(pairs);
          if (++calls == 1) await pending.future;
        },
      ))), child: const Text('开始'),
    )))));
    await tester.tap(find.text('开始'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙'));
    await tester.pump();
    final submit = tester.widget<TextButton>(find.widgetWithText(TextButton, '确认')).onPressed!;
    submit();
    submit();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(calls, 1);
    pending.completeError(const FormatException('来源已变更'));
    await tester.pumpAndSettle();
    expect(find.text('来源已变更'), findsOneWidget);
    expect(find.text('全选（1/2）'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('开始'), findsOneWidget);
    expect(calls, 2);
    expect(submissions.first, submissions.last);
    expect(submissions.last.single.last!['bookSourceName'], '甲');
  });

  for (final rss in [false, true]) {
    testWidgets('review additions and explicitly overwrite with retained fields rss=$rss', (tester) async {
      final name = rss ? 'sourceName' : 'bookSourceName';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      final base = {key: 'a', name: '原名', group: '甲，乙', 'customOrder': 9, 'enabled': 0,
        if (!rss) 'enabledExplore': 0};
      (List<List<Map?>>, Map<String, bool>)? result;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          result = await Navigator.push<(List<List<Map?>>, Map<String, bool>)>(context, MaterialPageRoute(
            builder: (_) => ImportRowsPanel(
              kind: rss ? 'rssSource' : 'bookSource', previous: {'a': base},
              options: const {'importKeepGroup': true, 'importKeepEnable': true},
              rows: [{key: 'a', name: '外部名称', 'enabled': true, 'lastUpdateTime': 2}, {key: 'b', name: '新来源'}],
            ),
          ));
        }, child: const Text('开始'),
      )))));
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }
      await tap(find.text('开始'));
      expect(find.text('确认'), findsOneWidget);
      expect(find.text('更新'), findsOneWidget);
      expect(find.textContaining('将覆盖 1 项'), findsOneWidget);
      await tap(find.text('取消全选（2/2）'));
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '确认')).onPressed, isNull);
      if (rss) await tap(find.text('全选（0/2）'));
      for (final action in [if (!rss) ...['选中更新源', '选中新增源'], '保留原名称']) {
        await tap(find.byTooltip('更多'));
        for (final title in ['选中更新源', '选中新增源']) {
          expect(find.text(title), rss ? findsNothing : findsOneWidget);
        }
        await tap(find.text(action));
      }
      await tap(find.text('自定义源分组'));
      await tap(find.text('添加分组'));
      await tester.enterText(find.byType(TextFormField), '丙');
      await tap(find.text('确定'));
      await tap(find.text('确认'));
      expect(result!.$1.first, [base, {...base, group: '甲,乙,丙', 'lastUpdateTime': 2}]);
      expect(result!.$1.last, [null, {key: 'b', name: '新来源', group: '丙'}]);
      expect(result!.$2.values.every((v) => v), isTrue);
    });
  }
}
