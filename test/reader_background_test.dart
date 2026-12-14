import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_background.dart';

void main() {
  for (final comic in [false, true]) {
    testWidgets('background editing, alpha and preset for comic=$comic', (tester) async {
      const channel = MethodChannel('funread/readerBackground');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff111111, 'text': 0xff222222, 'secondary': 0xff666666,
            'accent': 0xff003344, 'name': '', 'dark': true, 'underline': false, 'comic': comic, 'alpha': 17,
            'images': ['山水'], 'presets': ['纸张'],
            'icons': {for (final key in ['edit', 'image', 'import', 'export', 'delete']) key: pixel},
            'labels': {for (final key in ['name', 'edit', 'restore', 'dark', 'underline', 'textColor',
              'bgColor', 'import', 'export', 'delete', 'alpha', 'images', 'image', 'cancel', 'ok']) key: key},
          };
        }
        if (call.method == 'pickOption') {
          if (call.arguments.containsKey('initial')) {
            expect(call.arguments, {'title': 'name', 'initial': '', 'hint': 'name'});
            return ' 夜间 ';
          }
          expect(call.arguments['items'], ['纸张']);
          return 0;
        }
        if (call.method == 'preview') return pixel;
        if (call.method != 'height') calls.add(call);
        if (call.method == 'restore') return {'name': '纸张', 'alpha': 91, 'dark': false, 'underline': true};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
        width: 320, height: 480, child: ReaderBackground()))));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(comic ? 1 : 2));
      expect(find.text('文字'), findsOneWidget);
      final picker = find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'image');
      expect(tester.widget<Image>(picker).fit, BoxFit.contain);
      expect(tester.getSize(picker).width, 62);
      expect(tester.getCenter(find.byTooltip('import')).dy, tester.getCenter(find.byTooltip('delete')).dy);
      expect(tester.getBottomLeft(find.text('alpha')).dy, lessThan(tester.getCenter(find.byType(Slider)).dy));
      if (!comic) {
        final switches = find.byType(Switch);
        expect(tester.getCenter(switches.first).dx, tester.getCenter(switches.last).dx);
      }
      await tester.tap(find.byTooltip('edit'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments, ' 夜间 ');
      final alpha = tester.widget<Slider>(find.byType(Slider));
      alpha.onChanged!(39);
      alpha.onChangeEnd!(39);
      await tester.pumpAndSettle();
      await tester.tap(find.text('山水'));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, 0);
      await tester.tap(find.text('restore'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 91);
      expect(calls.map((c) => c.method), ['edit', 'alpha', 'release', 'background', 'restore']);
    });
  }
}
