import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/reader_theme.dart';

import 'store.dart';

void main() {
  testWidgets('reader uses the API decision for the surface and toolbar', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(
      config: const {'background': 0xffffffff, 'primary': 0xff000000},
      brightness: (color) => color == Colors.white ? Brightness.dark : Brightness.light,
      child: const Text('reader'),
    )));
    final theme = Theme.of(tester.element(find.text('reader')));
    expect(theme.brightness, Brightness.dark);
    expect(theme.appBarTheme.foregroundColor, Colors.black87);
  });

  test('theme contrast follows the AndroidX threshold even for transparent colors', () {
    expect(colorLight(0xffbbbbbb), isFalse);
    expect(colorLight(0x00bcbcbc), isTrue);
    expect(colorLight(0x8000ff00), isTrue);
    expect(colorLight(0xffff00ff), isFalse);
  });

  test(
    'Rust preserves name order, sorts times stably and keeps the global total',
    () {
      final store = testStore('readRecord', [
        ['phone', '安😀', 1200, 0],
        ['phone', '白', 700, 700],
        ['tablet', '白', 500, 500],
        ['phone', '长', 86458601, 500],
      ]);
      Map<String, dynamic> page(int sort) => recordPage((store, sort, ''));
      final filtered = recordPage((store, 0, '白'));
      expect(filtered['total'], '1天1分钟1秒');
      expect(filtered['rows'].single['time'], '1秒');
      expect(page(0)['total'], '1天1分钟1秒');
      expect(page(0)['rows'][0], {'name': '安😀', 'time': '1秒', 'date': ''});
      expect(page(1)['rows'].map((e) => e['name']), ['长', '安😀', '白']);
      expect(page(2)['rows'][0]['name'], '白');
      expect(() => recordPage((-1, 0, '')), throwsFormatException);
    },
  );
}
