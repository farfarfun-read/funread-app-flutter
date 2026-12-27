import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/library_reader.dart';

void main() {
  testWidgets('reflow preserves full text and surrogate pairs', (_) async {
    final text = List.filled(10, '甲😀乙\r\n第二行\n').join();
    for (final width in [110.0, 200.0]) {
      final offsets = pageOffsets(
        text,
        Size(width, 64),
        const TextStyle(fontSize: 16, height: 1.5),
        TextScaler.noScaling,
        TextDirection.ltr,
      );
      expect(offsets.length, greaterThan(1));
      expect(offsets.first, 0);
      for (final start in offsets) {
        expect(text.codeUnitAt(start) & 0xfc00, isNot(0xdc00));
      }
    }
  });
}
