import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/number_picker.dart';
import 'package:funread_app_flutter/settings.dart';
import 'package:funread_app_flutter/reader_choice.dart';

void main() {
  const theme = {
    'primary': 0xff111111, 'accent': 0xff0000ff, 'background': 0xffffffff,
    'secondary': 0xff999999, 'text': 0xff000000,
    'labels': {'cancel': '取消', 'ok': '确定'},
  };
  const options = {'min': 8, 'max': 16, 'value': 8, 'title': '字号', 'neutral': '默认'};

  testWidgets('320dp 下阈值弹窗保留两侧边距，四位数滚轮使用原版宽度', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => showNumberPicker(context, theme, const {
        'min': 0, 'max': 9999, 'value': 0, 'title': '滑动翻页阈值（0 = 系统默认值）',
      }),
      child: const Text('设置'),
    ))));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final dialog = find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;
    expect(tester.getRect(dialog), const Rect.fromLTWH(5, 179, 310, 282));
    expect(tester.getSize(find.byType(ReaderNumberPicker)), const Size(304, 282));
    expect(tester.getSize(find.byType(ListWheelScrollView)).width, 64);
    expect(find.text('9999'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderNumberPicker), findsNothing);
  });

  Future<List<Object?>> launch(WidgetTester tester, {int max = 16, String reset = '默认'}) async {
    final calls = <Object?>[];
    await tester.binding.setSurfaceSize(const Size(288, 304));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: ReaderNumberPicker(
      config: {...theme, ...options, 'max': max, 'neutral': reset}, onResult: calls.add,
    )));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('full screen preferences return a number and release on system back', (tester) async {
    const channel = MethodChannel('funread/settings');
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async =>
      call.method == 'config' ? {...theme, 'title': '主题', 'rows': []} : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    final responses = <Object?>[];
    void show() {
      messenger.handlePlatformMessage(channel.name, codec.encodeMethodCall(const MethodCall('number', options)),
        (result) => responses.add(codec.decodeEnvelope(result!)));
    }
    show();
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(responses, [8]);
    show();
    await tester.pumpAndSettle();
    await messenger.handlePlatformMessage(channel.name,
      codec.encodeMethodCall(const MethodCall('dismissPicker')), (_) {});
    await tester.pumpAndSettle();
    expect(responses, [8, null]);
    expect(find.text('主题'), findsOneWidget);
  });

  testWidgets('bottom panel preferences use the shared reader window', (tester) async {
    const channel = MethodChannel('funread/readerChoice');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') return {...theme, ...options, 'neutral': ''};
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ReaderChoicePanel()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    expect(calls.single.method, 'pick');
    expect(calls.single.arguments, 8);
  });

  testWidgets('previous item wraps to the end and confirmation fires once', (tester) async {
    final calls = await launch(tester);
    final wheel = tester.widget<Semantics>(find.byWidgetPredicate((widget) =>
      widget is Semantics && widget.properties.value == '8'));
    expect(wheel.properties.increasedValue, '9');
    expect(wheel.properties.decreasedValue, '16');
    await tester.tap(find.text('16'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.tap(find.text('取消'));
    expect(calls.single, 16);
  });

  testWidgets('manual entry supports large ranges and clamps at the maximum', (tester) async {
    final calls = await launch(tester, max: 2147483647, reset: '');
    expect(find.text('默认'), findsNothing);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2147483650');
    await tester.tap(find.text('确定'));
    expect(calls.single, 2147483647);
  });

  testWidgets('键入后直接点相邻一格以输入值为准，越过上限回到最小值', (tester) async {
    final calls = await launch(tester);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '15');
    await tester.pumpAndSettle();
    await tester.tap(find.text('16'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.getCenter(find.text('16')).dy, closeTo(tester.getCenter(find.byType(ListWheelScrollView)).dy, 1));
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    expect(calls, [8]);
  });

  testWidgets('粘贴超过整数范围的数字后按完成立即确认，保存设置允许的最大值', (tester) async {
    final calls = await launch(tester, max: 2147483647);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '214748364780010001200350');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.text('确定'));
    expect(calls, [2147483647]);
  });

  testWidgets('窄屏放大字号弹出键盘后，输入行与确认按钮仍可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 330);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = showNumberPicker(tester.element(find.byType(Scaffold)), theme,
        {...options, 'title': '滑动翻页阈值（0 = 系统默认值）'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 195);
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    expect(tester.getSize(input).height, greaterThanOrEqualTo(48));
    for (final target in [input, find.text('确定')]) {
      expect(tester.getRect(target).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(target).bottom, lessThanOrEqualTo(135));
    }
    await tester.enterText(input, '13');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await result, 13);
  });

  for (final button in ['默认', '取消']) {
    testWidgets('button $button does not submit a number', (tester) async {
      final calls = await launch(tester);
      await tester.tap(find.text(button));
      expect(calls.single, button == '取消' ? null : 'reset');
    });
  }
}
