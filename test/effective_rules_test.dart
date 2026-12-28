import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/effective_rules.dart';

void main() {
  for (final rows in [<String>[], ['Same', 'Same', '繁简转换']]) {
    testWidgets('effective rules keep the chapter order and repeated names ($rows)', (tester) async {
      final calls = <int>[];
      await tester.pumpWidget(MaterialApp(home: EffectiveRulesPanel(rows: rows, open: calls.add)));
      await tester.pumpAndSettle();
      expect(find.text('起效的替换'), findsOneWidget);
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
