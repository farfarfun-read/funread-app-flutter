import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/rule_list.dart';

void main() {
  for (final mode in ['dict', 'toc', 'picker']) {
    final toc = mode != 'dict', picker = mode == 'picker';
    testWidgets('rule selection, order and menus ($mode)', (tester) async {
      const channel = MethodChannel('funread/rules');
      final messenger = tester.binding.defaultBinaryMessenger;
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
            'text': 0xff111111, 'labels': {'enable': 'Enable', 'edit': 'Edit', 'delete': 'Delete',
              'more': 'More', 'top': 'Top', 'bottom': 'Bottom'},
            'edit': pixel, 'delete': pixel, 'secondary': 0xff444444, 'toc': toc, 'picker': picker,
          };
        }
        if (call.method == 'ready') {
          if (toc) {
            return [
              {'id': '-8', 'name': 'Same', 'enabled': true, 'selected': false, 'example': '第一章'},
              {'id': '9223372036854775807', 'name': 'Same', 'enabled': true, 'selected': false},
            ];
          }
          return [
            {'id': '雪', 'name': '雪', 'enabled': true, 'selected': false},
            {'id': 'Rain', 'name': 'Rain', 'enabled': false, 'selected': true},
            {'id': 'Wind', 'name': 'Wind', 'enabled': true, 'selected': false},
          ];
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
      await tester.pumpAndSettle();
      if (picker) {
        expect(find.byType(Radio<String>), findsNWidgets(2));
        expect(find.byType(Checkbox), findsNothing);
        await tester.tap(find.text('Same').last);
        expect(calls.last.method, 'choose');
        expect(calls.last.arguments, {'id': '9223372036854775807'});
        await tester.tap(find.byTooltip('Delete').first);
        expect(calls.last.method, 'delete');
        expect(calls.last.arguments, {'id': '-8'});
        return;
      }
      if (toc) {
        expect(find.text('第一章'), findsOneWidget);
        await tester.tap(find.text('Same').last);
        expect(calls.last.arguments, {'ids': ['9223372036854775807'], 'checked': true});
        for (final option in ['Top', 'Bottom', 'Delete']) {
          await tester.tap(find.byTooltip('More').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(option));
          await tester.pumpAndSettle();
          expect(calls.last.method, option.toLowerCase());
          expect(calls.last.arguments, {'id': '-8'});
        }
        return;
      }
      final height = tester.getTopLeft(find.text('Rain')).dy - tester.getTopLeft(find.text('雪')).dy;
      expect(height, closeTo(52 + 1 / tester.view.devicePixelRatio, .01));
      await tester.tap(find.text('Rain'));
      expect(calls.last.arguments, {'ids': ['Rain'], 'checked': false});
      await tester.tap(find.byType(Switch).at(1));
      expect(calls.last.arguments, {'id': 'Rain', 'enabled': true});
      await tester.tap(find.byTooltip('Edit').first);
      expect(calls.last.method, 'edit');
      expect(calls.last.arguments, {'id': '雪'});
      await tester.tap(find.byTooltip('Delete').last);
      expect(calls.last.method, 'delete');
      expect(calls.last.arguments, {'id': 'Wind'});

      final start = tester.getCenter(find.byType(Checkbox).first);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(0, 21));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.byType(Checkbox).last));
      await tester.pump();
      expect(calls.last.arguments, {'ids': ['Rain', 'Wind'], 'checked': true});
      await gesture.moveTo(start);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'ids': ['Wind', 'Rain'], 'checked': false});
      tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 2);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'move');
      expect(calls.last.arguments, {'id': '雪', 'target': 'Wind'});
    });
  }
}
