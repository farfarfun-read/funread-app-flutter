import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:funread_app_flutter/reading_settings.dart';
import 'package:funread_app_flutter/library_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled reader tables cover contextual characters and exclusions via FFI', () async {
    final traditional = await ReadingText.create('干部 干杯 发型 发现 㓆', {'converter': 2});
    expect(traditional.text, '幹部 乾杯 髮型 發現 𠗣');
    final simplified = await ReadingText.create('書 機車 槃 𠗣', {'converter': 1});
    expect(simplified.text, '书 機車 槃 㓆');
  });

  testWidgets('curl, vertical scrolling and a tap below the last line keep the page index', (tester) async {
    final pages = <int>[];
    final taps = <Offset>[];
    Widget show(int mode, int index) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          height: 360,
          child: ReadingPages(
            key: ValueKey(mode),
            text: '甲😀乙丙',
            starts: const [0, 3, 4],
            page: index,
            mode: mode,
            style: const TextStyle(fontSize: 20, color: Colors.black),
            paper: Colors.white,
            lookup: (_) {},
            mark: (_, _) {},
            onTap: taps.add,
            onPage: pages.add,
          ),
        ),
      ),
    );
    await tester.pumpWidget(show(3, 0));
    await tester.pumpWidget(show(3, 1));
    await tester.pump(const Duration(milliseconds: 175));
    await tester.pumpAndSettle();
    expect(find.text('乙'), findsOneWidget);
    await tester.tapAt(const Offset(160, 145));
    expect(taps.single, const Offset(160, 145));
    await tester.pumpWidget(show(4, 1));
    await tester.dragFrom(const Offset(160, 320), const Offset(0, -286));
    await tester.pumpAndSettle();
    expect(pages.last, 2);
    expect(find.text('丙'), findsOneWidget);
  });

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
