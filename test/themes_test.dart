import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/themes.dart';
import 'package:funread_app_flutter/reader_theme.dart';

void main() {
  testWidgets('工具栏菜单贴右边，长列表保留滚动，返回或点击外侧不提交选择', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var count = 3;
    final chosen = <int>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.symmetric(vertical: 24)),
        child: child!,
      ),
      home: Scaffold(appBar: AppBar(actions: [
        readerMenuButton<int>(tooltip: '章节操作', onSelected: chosen.add, itemBuilder: (_) => [
          for (var i = 0; i < count; i++) PopupMenuItem(value: i, child: Text('选项 $i')),
        ]),
      ])),
    ));
    Future<void> open() async {
      await tester.tap(find.byTooltip('章节操作'));
      await tester.pumpAndSettle();
    }
    await open();
    final first = find.byType(PopupMenuItem<int>).first;
    expect(tester.getRect(first), const Rect.fromLTWH(124, 76, 196, 48));
    await tester.tapAt(const Offset(50, 130));
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    count = 16;
    await open();
    expect(tester.getRect(first).top, 52);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('选项 0'), findsNothing);
    expect(chosen, isEmpty);
    await open();
    await tester.ensureVisible(find.text('选项 15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选项 15'));
    await tester.pumpAndSettle();
    expect(chosen, [15]);
  });

  testWidgets('我的设置标题与说明保留 3dp 间隔，系统放大字体时行高随内容增长', (tester) async {
    var taps = 0;
    double height = 0;
    for (final scale in [1.0, 1.3]) {
      await tester.pumpWidget(MaterialApp(home: Material(child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Align(alignment: Alignment.topLeft, child: SizedBox(width: 320, child: ListView(children: [
          preferenceRow(
            const {'text': 0xff222222, 'background': 0xfff6f7fb},
            '书源管理', '新建、导入、编辑或管理书源', () => taps++, leading: const Icon(Icons.book),
          ),
          preferenceRow(
            const {'text': 0xff222222, 'background': 0xfff6f7fb},
            'TXT 目录规则', '配置 TXT 目录规则', () {}, leading: const Icon(Icons.list),
          ),
        ]))),
      ))));
      final title = tester.getRect(find.text('书源管理'));
      expect(title.left, 56);
      expect(tester.widget<Text>(find.text('书源管理')).style!.fontSize, scale == 1 ? 16 : 21);
      expect(tester.widget<Text>(find.text('配置 TXT 目录规则')).style!.fontSize, scale == 1 ? 13 : 17);
      expect(tester.getTopLeft(find.text('新建、导入、编辑或管理书源')).dy - title.bottom, 3);
      final summary = tester.getSize(find.text('新建、导入、编辑或管理书源')).height;
      expect(tester.getSize(find.text('配置 TXT 目录规则')).height, summary);
      expect(summary, (scale * 13 * 1.5).roundToDouble());
      final next = tester.getSize(find.byType(InkWell).first).height;
      expect(tester.getSize(find.byType(InkWell).last).height, next);
      expect(next, greaterThan(height));
      height = next;
      await tester.tap(find.text('书源管理'));
      await tester.pumpAndSettle();
    }
    expect(taps, 2);
  });

  testWidgets('设置行复用日夜与禁用开关配色，选项保留 30dp 高和两侧间距', (tester) async {
    for (final night in [false, true]) {
      final colors = {'primary': 0xff101010, 'accent': 0xff006400, 'text': 0xff222222,
        'background': night ? 0xff161b29 : 0xfff6f7fb};
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: colors, child: Material(child: ListView(children: [
        preferenceSwitch(colors, '显示发现', '', false, (_) {}),
        preferenceRow(colors, '语言', '', () {}, trailing: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8), child: preferenceValue(colors, '跟随系统'))),
      ])))));
      final theme = SwitchTheme.of(tester.element(find.byType(Switch)));
      final thumb = theme.thumbColor!;
      final track = theme.trackColor!;
      const disabled = {WidgetState.disabled, WidgetState.selected};
      expect(thumb.resolve({}), Color(night ? 0xffbdbdbd : 0xfffafafa));
      expect(track.resolve({}), Color(night ? 0x4dffffff : 0x43000000));
      expect(thumb.resolve({WidgetState.selected}), Color(night ? 0xff006e00 : 0xff006400));
      expect(track.resolve({WidgetState.selected}), Color(night ? 0x80006e00 : 0x80006400));
      expect(thumb.resolve(disabled), Color(night ? 0xff424242 : 0xffbdbdbd));
      expect(track.resolve(disabled), Color(night ? 0x1affffff : 0x1f000000));
      expect(tester.getSize(find.ancestor(of: find.text('语言'), matching: find.byType(InkWell))).height, 66);
    }
  });

  testWidgets('设置开关可点文字或开关本身，禁用后保留说明且不能更改', (tester) async {
    const colors = {'text': 0xff222222, 'background': 0xfff6f7fb};
    final changes = <bool>[];
    await tester.pumpWidget(MaterialApp(home: Material(child: StatefulBuilder(
      builder: (context, refresh) => ListView(children: [
        preferenceSwitch(colors, '显示书名', '封面上显示书名', changes.lastOrNull ?? false,
            (value) => refresh(() => changes.add(value))),
        preferenceSwitch(colors, '显示作者', '封面上显示作者', true, null),
        preferenceSwitch(colors, '显示发现', '', false, changes.add),
      ]),
    ))));
    await tester.tap(find.text('显示书名'));
    await tester.pumpAndSettle();
    expect(changes, [true]);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('显示作者'));
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
    expect(tester.widget<Switch>(find.byType(Switch).at(1)).onChanged, isNull);
    expect(find.text('封面上显示作者'), findsOneWidget);
    expect(tester.getSize(find.ancestor(of: find.text('显示发现'), matching: find.byType(InkWell))).height, 63);
  });

  testWidgets('Web 服务地址长按打开操作菜单，不触发开关', (tester) async {
    const url = 'http://192.168.0.20:1122';
    var held = 0;
    final changes = <bool>[];
    await tester.pumpWidget(MaterialApp(home: Material(child: preferenceSwitch(
      const {'background': 0xfff6f7fb, 'text': 0xff222222}, 'Web 服务', url, true, changes.add,
      leading: const Icon(Icons.public), hold: () => held++,
    ))));
    await tester.longPress(find.text(url));
    expect(held, 1);
    expect(changes, isEmpty);
    await tester.tap(find.text('Web 服务'));
    expect(changes, [false]);
  });

  testWidgets('WebDav 英文目录与设备名不套用中文说明行高', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Material(child: ListView(children: [
      for (final label in ['funread', 'sdk_gphone64_x86_64', '输入你的服务器地址'])
        preferenceRow(const {'text': 0xff222222, 'background': 0xfff6f7fb}, '子文件夹', label, null),
    ]))));
    final chinese = tester.getSize(find.text('输入你的服务器地址')).height;
    for (final label in ['funread', 'sdk_gphone64_x86_64']) {
      expect(tester.getSize(find.text(label)).height, lessThan(chinese));
    }
  });

  testWidgets('apply and share the selected theme, confirm deletion and refresh after import', (tester) async {
    const channel = MethodChannel('funread/themes');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'share': pixel, 'delete': pixel, 'primary': 0xff000000, 'text': 0xff111111,
          'background': 0xffffffff, 'revision': 4, 'titles': ['白天', '深夜'],
          'labels': {'title': '主题列表', 'share': '分享', 'delete': '删除',
            'confirm': '确认删除？', 'yes': '是', 'no': '否'}};
      }
      calls.add(call);
      return switch (call.method) {
        'delete' => {'revision': 5, 'titles': ['深夜']},
        'import' => {'revision': 6, 'titles': ['深夜', '阅读😀']},
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(288, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ThemesPanel()));
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap(find.text('白天'));
    await tap(find.byTooltip('分享').last);
    await tap(find.byTooltip('删除').first);
    expect(find.text('确认删除？'), findsOneWidget);
    await tap(find.text('否'));
    expect(calls.map((c) => c.method), ['apply', 'share']);
    expect(calls.first.arguments, {'revision': 4, 'index': 0});
    expect(calls.last.arguments, {'revision': 4, 'index': 1});
    await tap(find.byTooltip('删除').first);
    await tap(find.text('是'));
    expect(calls.last.arguments, {'revision': 4, 'index': 0});
    expect(find.text('白天'), findsNothing);
    await tap(find.text('剪贴板导入'));
    expect(calls.last.arguments['revision'], 5);
    await tap(find.text('阅读😀'));
    expect(calls.last.arguments, {'revision': 6, 'index': 1});
    expect(calls.map((c) => c.method), ['apply', 'share', 'delete', 'import', 'apply']);
  });
}
