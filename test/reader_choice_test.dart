import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_choice.dart';

void main() {
  for (final radio in [false, true]) {
    testWidgets('standalone choice menu exposes five entries and cancel for radio=$radio', (tester) async {
      const channel = MethodChannel('funread/readerChoice');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'text': 0xff111111, 'background': 0xffeeeeee, 'secondary': 0xff555555,
            'accent': 0xff0000ff, 'labels': {'cancel': 'Cancel'}, 'selected': radio ? 1 : -2,
            'title': '选择', 'items': ['一', '二', '三', '四', '五'],
          };
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(
        width: 320, height: radio ? 350 : 302, child: const ReaderChoicePanel()))));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.radio_button_checked), radio ? findsOneWidget : findsNothing);
      expect(find.text('CANCEL'), radio ? findsOneWidget : findsNothing);
      await tester.tap(find.text('五'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'pick');
      expect(calls.single.arguments, 4);
      if (radio) {
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'cancel');
      }
    });
  }
}
