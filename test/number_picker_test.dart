import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/number_picker.dart';

void main() {
  const channel = MethodChannel('funread/numberPicker');
  Future<List<MethodCall>> launch(WidgetTester tester, {int max = 16, String reset = '默认'}) async {
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff111111, 'accent': 0xff0000ff, 'background': 0xffffffff,
          'secondary': 0xff999999, 'text': 0xff000000,
          'min': 8, 'max': max, 'value': 8, 'title': '字号', 'neutral': reset,
          'labels': {'cancel': '取消', 'ok': '确定'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(288, 304));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: NumberPickerPanel()));
    await tester.pumpAndSettle();
    return calls;
  }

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
    expect(calls.single.method, 'ok');
    expect(calls.single.arguments, 16);
  });

  testWidgets('manual entry supports large ranges and clamps at the maximum', (tester) async {
    final calls = await launch(tester, max: 2147483647, reset: '');
    expect(find.text('默认'), findsNothing);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2147483650');
    await tester.tap(find.text('确定'));
    expect(calls.single.arguments, 2147483647);
  });

  for (final button in ['默认', '取消']) {
    testWidgets('button $button does not submit a number', (tester) async {
      final calls = await launch(tester);
      await tester.tap(find.text(button));
      expect(calls.single.method, button == '取消' ? 'cancel' : 'reset');
      expect(calls.single.arguments, isNull);
    });
  }
}
