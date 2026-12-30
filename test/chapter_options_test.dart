import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapter_options.dart';

void main() {
  for (final simulation in [false, true]) {
    testWidgets('章节表单保留空输入、日期及失败草稿，模拟追读 $simulation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 580));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final calls = <(int?, int?, bool, DateTime)>[];
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
        TextButton(onPressed: () => showDialog<bool>(context: context, builder: (_) => ChapterOptionsPanel(
          colors: const {'text': 0xff000000, 'background': 0xffffffff, 'primary': 0xff334455, 'accent': 0xff334455},
          enabled: simulation ? false : null, date: DateTime(2024, 2, 29), first: 1, value: 20,
          save: (first, last, enabled, date) async {
            calls.add((first, last, enabled, date));
            if (calls.length == 1) throw const FormatException('请重试');
          },
        )), child: const Text('打开')),
      ))));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      final title = find.text(simulation ? '模拟追读' : '离线缓存');
      expect(title, findsOneWidget);
      expect(tester.getTopLeft(title).dx, 24);
      if (simulation) {
        expect(tester.getSize(fields.first).width, 47);
        expect(tester.getSize(fields.last).width, 42);
        expect(tester.getTopLeft(fields.first).dx, 136);
        expect(tester.getTopLeft(fields.last).dx, 242);
        expect(tester.widget<TextField>(find.byType(TextField).last).textAlign, TextAlign.center);
        expect(tester.getCenter(fields.first).dy, tester.getCenter(fields.last).dy);
        final label = tester.getRect(find.text('日更章数'));
        expect(label.height, tester.getRect(find.text('起始章节')).height);
        expect(label.left, greaterThanOrEqualTo(tester.getRect(fields.first).right));
        expect(label.right, lessThan(tester.getRect(fields.last).left));
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2024-02-29'));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
        await tester.pumpAndSettle();
      } else {
        expect(tester.getSize(fields.first).width, 60);
        expect(find.byType(Switch), findsNothing);
      }
      await tester.enterText(fields.first, '12a3456');
      await tester.enterText(fields.last, '');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(calls.single, (12345, null, simulation, DateTime(2024, 2, 29)));
      expect(find.textContaining('请重试'), findsOneWidget);
      expect(find.text('12345'), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(calls.last, calls.first);
      expect(title, findsNothing);
    });
  }
}
