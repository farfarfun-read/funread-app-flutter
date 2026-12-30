import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/manga_settings.dart';
import 'package:funread_app_flutter/manga_footer.dart';

void main() {
  testWidgets('页脚使用当前语言资源，未覆盖字段回退原版文案', (tester) async {
    await tester.pumpWidget(MaterialApp(home: AppLabels(
      labels: const {'manga_footer_config': 'Footer', 'show': 'Show', 'manga_check_page_number': 'Pages'},
      child: MangaFooterPanel(saved: '', changed: (_) {}),
    )));
    expect(find.text('Footer'), findsOneWidget);
    expect(find.text('Show'), findsOneWidget);
    expect(find.text('Pages'), findsOneWidget);
    expect(find.text('《总进度和文案》隐藏'), findsOneWidget);
  });


  test('all footer combinations preserve label order, UTF-16 and trailing spaces', () {
    const keys = ['name', 'page', 'pageLabel', 'chapter', 'chapterLabel', 'ratio', 'ratioLabel'];
    const labels = {'page': '页', 'chapter': '章', 'progress': '进度'};
    for (var mask = 0; mask < 128; mask++) {
      final hide = List.generate(7, (i) => (mask & (1 << i)) != 0);
      final flags = mangaFlags('');
      for (var i = 0; i < 7; i++) {
        flags[keys[i]] = hide[i];
      }
      final restored = mangaFlags(mangaFooterJson(flags));
      expect(restored, flags);
      for (final name in ['', '第一话😀', '\ud800']) {
        final expected = [
          if (!hide[0]) '$name ',
          if (!hide[1]) hide[2] ? '3/6 ' : '页3/6 ',
          if (!hide[3]) hide[4] ? '2/4 ' : '章2/4 ',
          if (!hide[5]) hide[6] ? '37.5%' : '进度37.5%',
        ].join();
        const numbers = [2, 6, 1, 4];
        expect(mangaFooterText(hide, [name, '页', '章', '进度', '37.5%'], numbers), expected);
        expect(mangaLabel(restored, labels, {'name': name, 'numbers': numbers, 'ratio': '37.5%'}), expected);
      }
    }
    expect(mangaFlags('bad'), mangaFlags(''));
    expect(mangaColorJson(mangaColors('[]')), '');
    expect(mangaColorJson(mangaColors('{"l":1e309}')), '');
    expect(mangaColors('{"l":-3,"a":309,"b":3}'), [0, 0, 0, 3, 255]);
  });

  testWidgets('manga footer flags remain independent when hidden', (tester) async {
    final calls = <String>[];
    const flags = ['chapterLabel', 'chapter', 'name', 'pageLabel', 'page', 'ratioLabel', 'ratio'];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 288,
            height: 400,
            child: MangaFooterPanel(
              saved: '{"hideChapter":true}',
              changed: calls.add,
              labels: {
                for (final key in [
                  ...flags,
                  'title',
                  'chapters',
                  'pages',
                  'progress',
                  'footer',
                  'show',
                  'hide',
                  'left',
                  'center',
                ])
                  key: key,
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).elementAt(1).value, true);
    final expected = mangaFlags('{"hideChapter":true}');
    expect(find.byType(Checkbox), findsNWidgets(7));
    expect(find.byType(Radio<bool>), findsNWidgets(4));
    for (final key in [...flags, 'hide', 'center', 'show', 'left']) {
      await tester.ensureVisible(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      final field = switch (key) {
        'hide' || 'show' => 'hidden',
        'left' => 'center',
        _ => key,
      };
      expected[field] = !['chapter', 'show', 'left'].contains(key);
      expect(mangaFlags(calls.last), expected);
    }
    expect(calls, hasLength(11));
  });
}
