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
}
