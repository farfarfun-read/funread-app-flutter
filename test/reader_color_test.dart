import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_color.dart';

void main() {
  const channel = MethodChannel('funread/readerColor');
  Future<List<MethodCall>> open(WidgetTester tester, {bool custom = false}) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff333333,
          'labels': {'title': '选择颜色', 'custom': '自定义', 'presets': '预设', 'ok': '选择',
            'hue': '色相', 'saturation': '饱和度', 'brightness': '亮度'},
          'custom': custom, 'color': -1,
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(restorationScopeId: 'readerColor', home: ReaderColor()));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('preset, shade and custom selections stay drafts until confirmed', (tester) async {
    final calls = await open(tester);
    await tester.tap(find.byTooltip('#F44336'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    final shade = find.byTooltip('#FEECEB');
    await tester.tap(shade);
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    for (final axis in ['饱和度', '亮度', '色相']) {
      expect(find.bySemanticsLabel(axis), findsOneWidget);
    }
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'FEECEB');
    await tester.enterText(find.byType(TextField), '#ff0000');
    await tester.pump();
    final hue = tester.getSemantics(find.bySemanticsLabel('色相'));
    expect(hue.increasedValue, '1%');
    expect(hue.decreasedValue, '0%');
    await tester.enterText(find.byType(TextField), '#123abc');
    await tester.pumpAndSettle();
    expect(find.text('#'), findsNothing);
    expect(calls, isEmpty);
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '#123abc');
    expect(calls, isEmpty);
    await tester.tap(find.text('选择'));
    expect(calls.single.method, 'select');
    expect(calls.single.arguments, 0x123abc);
  });

  testWidgets('窄屏色盘可拖动色相，在预置与自定义之间保留草稿，确认返回颜色', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    final result = pickReaderColor(tester.element(find.byType(Scaffold)),
      const {'background': 0xffeceff8, 'primary': 0xff2435c8}, 0xffff0000, custom: true);
    await tester.pumpAndSettle();
    expect(find.text('选择颜色'), findsOneWidget);
    expect(tester.getRect(find.bySemanticsLabel('色相')), const Rect.fromLTWH(258, 134, 30, 283));
    expect(tester.getRect(find.byType(TextField)).left, 224);
    expect(tester.widget<TextField>(find.byType(TextField)).style!.fontFamily, 'monospace');
    for (final label in ['饱和度', '亮度', '色相']) {
      final axis = tester.getSemantics(find.bySemanticsLabel(label));
      expect(axis.rect.height, 283);
      expect(axis.rect.width, greaterThan(0));
    }
    await tester.tap(find.bySemanticsLabel('色相'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '00FFFF');
    await tester.tap(find.text('预置颜色'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('#F44336'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义颜色'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'F44336');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(await result, 0xfff44336);
  });

  testWidgets('reader color dismissal never commits the draft', (tester) async {
    final calls = await open(tester, custom: true);
    await tester.enterText(find.byType(TextField), '00ff00');
    await tester.tapAt(const Offset(3, 3));
    expect(calls.single.method, 'cancel');
    expect(calls.single.arguments, isNull);
  });

  testWidgets('多个相同白色块分别选中，恢复后再次点同一色块才确认', (tester) async {
    final calls = await open(tester);
    final white = find.byTooltip('#FFFFFF');
    final mark = find.byIcon(Icons.check);
    expect(white, findsNWidgets(6));
    expect(mark, findsOneWidget);
    expect(tester.getCenter(mark), tester.getCenter(white.first));
    for (final index in [1, 2]) {
      await tester.tap(white.at(index));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(mark, findsOneWidget);
      expect(tester.getCenter(mark), tester.getCenter(white.at(index)));
    }
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(tester.getCenter(mark), tester.getCenter(white.at(2)));
    await tester.tap(white.at(2));
    expect(calls.single.method, 'select');
    expect(calls.single.arguments, 0xffffff);
  });

  testWidgets('手输颜色保留在预置色盘，切换主色不会挤掉上次的自定义颜色', (tester) async {
    final calls = await open(tester, custom: true);
    await tester.enterText(find.byType(TextField), '123abc');
    await tester.tap(find.text('预设'));
    await tester.pumpAndSettle();
    final custom = find.byTooltip('#123ABC');
    final position = tester.getCenter(custom);
    for (final (code, ink) in [('#FFC107', Colors.white), ('#FFEB3B', Colors.black)]) {
      await tester.tap(find.byTooltip(code));
      await tester.pumpAndSettle();
      expect(tester.getCenter(custom), position);
      expect(tester.widget<Icon>(find.byIcon(Icons.check)).color, ink);
    }
    await tester.tap(custom);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('选择'));
    expect(calls.single.arguments, 0x123abc);
  });

  testWidgets('用色盘接管十六进制输入时收起键盘，预览块确认新颜色', (tester) async {
    final calls = await open(tester, custom: true);
    await tester.enterText(find.byType(TextField), 'ff0000');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.bySemanticsLabel('色相'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '00FFFF');
    await tester.tap(find.bySemanticsLabel('#00FFFF'));
    expect(calls.single.arguments, 0x00ffff);
  });

  testWidgets('带透明通道的初始色按原值显示和保存，色调调整沿用其透明度', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    const theme = {'background': 0xffffffff, 'primary': 0xff2435c8};
    final result = pickReaderColor(tester.element(find.byType(Scaffold)), theme, 0x80123456);
    await tester.pumpAndSettle();
    expect(find.byTooltip('#123456'), findsOneWidget);
    await tester.tap(find.byTooltip('#F44336'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('#FEECEB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(await result, 0x80feeceb);
  });

  testWidgets('连续确认只关闭颜色弹窗一次，底层阅读设置仍然保留', (tester) async {
    const theme = {'background': 0xffffffff, 'primary': 0xff2435c8};
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Navigator.of(tester.element(find.byType(Scaffold))).push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('阅读设置')),
    ));
    await tester.pumpAndSettle();
    final result = pickReaderColor(tester.element(find.text('阅读设置')), theme, 0xff121212);
    await tester.pumpAndSettle();
    final confirm = tester.widget<TextButton>(find.widgetWithText(TextButton, '确认')).onPressed!;
    await tester.tap(find.text('确认'));
    // A second callback can already be queued as the dialog starts closing.
    confirm();
    await tester.pumpAndSettle();
    expect(await result, 0xff121212);
    expect(find.text('阅读设置'), findsOneWidget);
    expect(find.byType(ReaderColor), findsNothing);
  });
}
