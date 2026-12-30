import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_background.dart';

void main() {
  testWidgets('窄屏放大字号时颜色按钮和导入导出分行，仍能修改名称和恢复布局', (tester) async {
    final actions = <String>[];
    await tester.binding.setSurfaceSize(const Size(240, 750));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.7)),
      child: ReaderBackgroundControls(
        config: const {
          'background': 0xffeceff8, 'primary': 0xff2435c8, 'text': 0xff222222,
          'secondary': 0xff666666, 'accent': 0xff003344, 'name': '午夜的读书时光',
          'dark': true, 'underline': false, 'alpha': 80, 'images': [],
          'labels': {
            'name': '样式名称：', 'edit': '编辑', 'restore': '恢复', 'dark': '深色状态栏图标',
            'underline': '文字下划线', 'textColor': '文字颜色', 'bgColor': '背景颜色',
            'import': '导入', 'export': '导出', 'delete': '删除', 'alpha': '背景透明度',
            'images': '背景图片', 'image': '选择图片',
          },
        },
        preview: (_) async => null, action: (action, _) async => actions.add(action),
      ),
    )));
    await tester.pumpAndSettle();
    final foreground = find.text('文字颜色');
    final background = find.text('背景颜色');
    expect(tester.getCenter(foreground).dy, tester.getCenter(background).dy);
    expect(tester.getSize(foreground).width, greaterThan(60));
    expect(tester.getBottomLeft(background).dy, lessThan(tester.getTopLeft(find.byTooltip('导入')).dy));
    for (final target in [find.byTooltip('编辑'), find.text('恢复'), foreground, background,
        find.byTooltip('导入'), find.byTooltip('导出'), find.byTooltip('删除')]) {
      await tester.tap(target);
    }
    expect(actions, ['edit', 'restore', 'textColor', 'bgColor', 'import', 'export', 'delete']);
    expect(tester.takeException(), isNull);
  });

  for (final comic in [false, true]) {
    testWidgets('background editing, alpha and preset for comic=$comic', (tester) async {
      const channel = MethodChannel('funread/readerBackground');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff111111, 'text': 0xff222222, 'secondary': 0xff666666,
            'accent': 0xff003344, 'name': '', 'dark': true, 'underline': false, 'comic': comic, 'alpha': 17,
            'images': ['山水'], 'presets': ['纸张'],
            'icons': {for (final key in ['edit', 'image', 'import', 'export', 'delete']) key: pixel},
            'labels': {for (final key in ['name', 'edit', 'restore', 'dark', 'underline', 'textColor',
              'bgColor', 'import', 'export', 'delete', 'alpha', 'images', 'image', 'cancel', 'ok']) key: key},
          };
        }
        if (call.method == 'pickOption') {
          if (call.arguments.containsKey('initial')) {
            expect(call.arguments, {'title': 'name', 'initial': '', 'hint': 'name'});
            return ' 夜间 ';
          }
          expect(call.arguments['items'], ['纸张']);
          return 0;
        }
        if (call.method == 'preview') return pixel;
        if (call.method != 'height') calls.add(call);
        if (call.method == 'restore') return {'name': '纸张', 'alpha': 91, 'dark': false, 'underline': true};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
        width: 320, height: 480, child: ReaderBackground()))));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(comic ? 1 : 2));
      expect(find.text('文字'), findsOneWidget);
      final picker = find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'image');
      expect(tester.widget<Image>(picker).fit, BoxFit.contain);
      expect(tester.getSize(picker).width, 62);
      expect(tester.getCenter(find.byTooltip('bgColor')).dy, tester.getCenter(find.byTooltip('import')).dy);
      expect(tester.getCenter(find.byTooltip('import')).dy, tester.getCenter(find.byTooltip('delete')).dy);
      expect(tester.getBottomLeft(find.text('alpha')).dy, lessThan(tester.getCenter(find.byType(Slider)).dy));
      if (!comic) {
        final switches = find.byType(Switch);
        expect(tester.getCenter(switches.first).dx, tester.getCenter(switches.last).dx);
      }
      await tester.tap(find.byTooltip('edit'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments, ' 夜间 ');
      final alpha = tester.widget<Slider>(find.byType(Slider));
      alpha.onChanged!(39);
      alpha.onChangeEnd!(39);
      await tester.pumpAndSettle();
      await tester.tap(find.text('山水'));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, 0);
      await tester.tap(find.text('restore'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 91);
      expect(calls.map((c) => c.method), ['edit', 'alpha', 'release', 'background', 'restore']);
    });
  }
}
