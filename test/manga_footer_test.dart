import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/manga_footer.dart';

void main() {
  testWidgets('manga footer flags remain independent when hidden', (tester) async {
    const channel = MethodChannel('funread/mangaFooter');
    final calls = <MethodCall>[];
    const flags = ['chapterLabel', 'chapter', 'name', 'pageLabel', 'page', 'ratioLabel', 'ratio'];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'text': 0xff222222, 'accent': 0xff00aa44, 'background': 0xffffffff,
          'flags': {for (final key in [...flags, 'hidden', 'center']) key: key == 'chapter'},
          'labels': {for (final key in [...flags, 'title', 'chapters', 'pages', 'progress',
            'footer', 'show', 'hide', 'left', 'center']) key: key},
        };
      }
      if (call.method != 'height') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 288, height: 400, child: MangaFooterPanel()))));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(7));
    expect(find.byType(Radio<bool>), findsNWidgets(4));
    for (final key in [...flags, 'hide', 'center', 'show', 'left']) {
      await tester.ensureVisible(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, !['chapter', 'show', 'left'].contains(key));
    }
    expect(calls.map((c) => c.method), [...flags, 'hidden', 'center', 'hidden', 'center']);
  });
}
