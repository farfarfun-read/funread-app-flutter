import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> waitForPanel(WidgetTester tester, int count) async {
  for (var i = 0; i < 100 && find.byType(Slider).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  final icons = find.descendant(of: find.byType(ImageIcon), matching: find.byType(RawImage));
  expect(icons, findsNWidgets(count));
  expect(tester.widgetList<RawImage>(icons).every((icon) => icon.image != null), isTrue);
}
