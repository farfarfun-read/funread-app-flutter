import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/reader_theme.dart';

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
      Map<String, dynamic> page(int sort) => recordPage(
        jsonEncode({
          'total': 86461001,
          'sort': sort,
          'records': [
            {
              'bookName': '安😀',
              'readTime': 1200,
              'lastRead': 0,
              'date': '1970-01-01',
            },
            {
              'bookName': '白',
              'readTime': 1200,
              'lastRead': 700,
              'date': '1970-01-01',
            },
            {
              'bookName': '长',
              'readTime': 60000,
              'lastRead': 500,
              'date': '1970-01-01',
            },
          ],
        }),
      );
      expect(page(0)['total'], '1天1分钟1秒');
      expect(page(0)['rows'][0], {'name': '安😀', 'time': '1秒', 'date': ''});
      expect(page(1)['rows'].map((e) => e['name']), ['长', '安😀', '白']);
      expect(page(2)['rows'][0]['name'], '白');
      expect(() => recordPage('null'), throwsFormatException);
    },
  );
}
