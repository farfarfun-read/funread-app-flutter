import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/effective_rules.dart';

void main() {
  for (final rows in [<String>[], ['Same', 'Same', '繁简转换']]) {
    testWidgets('effective rules keep the chapter order and repeated names ($rows)', (tester) async {
      const channel = MethodChannel('funread/effectiveRules');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff000000, 'text': 0xff111111,
            'labels': {'title': 'Rules'}, 'rules': rows,
          };
        }
        expect(call.method, 'open');
        calls.add(call.arguments as int);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: EffectiveRulesPanel()));
      await tester.pumpAndSettle();
      expect(find.text('Rules'), findsOneWidget);
      if (rows.isEmpty) {
        expect(find.text('繁简转换'), findsNothing);
      } else {
        await tester.tap(find.text('Same').last);
        await tester.tap(find.text('繁简转换'));
        expect(calls, [1, 2]);
      }
    });
  }
}
