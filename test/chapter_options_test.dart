import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapter_options.dart';

void main() {
  for (final simulation in [false, true]) {
    testWidgets('chapter form preserves empty fields and date, simulation=$simulation', (tester) async {
      const channel = MethodChannel('funread/chapterOptions');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'simulation': simulation, 'enabled': false, 'date': '2024-02-29',
            'start': 1, 'value': 20, 'text': 0xff000000,
            'background': 0xffffffff, 'primary': 0xff334455, 'accent': 0xff334455,
            'labels': {for (final key in ['title', 'start', 'end', 'chapter', 'to', 'cancel',
              'ok', 'enabled', 'first', 'daily', 'date']) key: key},
          };
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
        width: 320, height: 580, child: ChapterOptionsPanel()))));
      await tester.pumpAndSettle();
      if (!simulation) {
        expect(tester.getSize(find.byType(TextFormField).first).width, 60);
        expect(tester.getTopLeft(find.text('title')).dx - tester.getTopLeft(find.byType(ChapterOptionsPanel)).dx, 24);
      }
      if (simulation) {
        expect(tester.getCenter(find.byType(TextFormField).first).dy,
          tester.getCenter(find.byType(TextFormField).last).dy);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2024-02-29'));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
        await tester.pumpAndSettle();
        expect(calls.map((c) => c.method), ['openDate', 'closeDate']);
      }
      await tester.enterText(find.byType(TextFormField).first, '12a3456');
      await tester.enterText(find.byType(TextFormField).last, '');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'save');
      expect(calls.last.arguments, {
        'start': '12345', 'value': '', 'enabled': simulation, 'date': '2024-02-29',
      });
    });
  }
}
