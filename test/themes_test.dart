import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/themes.dart';
import 'package:funread_app_flutter/reader_theme.dart';

void main() {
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
        ]))),
      ))));
      final title = tester.getRect(find.text('书源管理'));
      expect(title.left, 56);
      expect(tester.getTopLeft(find.text('新建、导入、编辑或管理书源')).dy - title.bottom, 3);
      final next = tester.getSize(find.byType(InkWell)).height;
      expect(next, greaterThan(height));
      height = next;
      await tester.tap(find.text('书源管理'));
      await tester.pumpAndSettle();
    }
    expect(taps, 2);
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
