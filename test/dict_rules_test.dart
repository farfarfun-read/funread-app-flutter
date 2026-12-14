import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/dict_rules.dart';

void main() {
  testWidgets('dictionary selection reverses on retreat and actions use rule names', (tester) async {
    const channel = MethodChannel('funread/dictRules');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'text': 0xff111111, 'labels': {'enable': 'Enable', 'edit': 'Edit', 'delete': 'Delete'},
          'edit': pixel, 'delete': pixel,
        };
      }
      if (call.method == 'ready') {
        return [
          {'name': '雪', 'enabled': true, 'selected': false},
          {'name': 'Rain', 'enabled': false, 'selected': true},
          {'name': 'Wind', 'enabled': true, 'selected': false},
        ];
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: DictRulesScreen()));
    await tester.pumpAndSettle();
    final height = tester.getTopLeft(find.text('Rain')).dy - tester.getTopLeft(find.text('雪')).dy;
    expect(height, closeTo(52 + 1 / tester.view.devicePixelRatio, .01));
    await tester.tap(find.text('Rain'));
    expect(calls.last.arguments, {'names': ['Rain'], 'checked': false});
    await tester.tap(find.byType(Switch).at(1));
    expect(calls.last.arguments, {'name': 'Rain', 'enabled': true});
    await tester.tap(find.byTooltip('Edit').first);
    expect(calls.last.method, 'edit');
    expect(calls.last.arguments, {'name': '雪'});
    await tester.tap(find.byTooltip('Delete').last);
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments, {'name': 'Wind'});

    final start = tester.getCenter(find.byType(Checkbox).first);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, 21));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.byType(Checkbox).last));
    await tester.pump();
    expect(calls.last.arguments, {'names': ['Rain', 'Wind'], 'checked': true});
    await gesture.moveTo(start);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'names': ['Wind', 'Rain'], 'checked': false});
    tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'move');
    expect(calls.last.arguments, {'name': '雪', 'target': 'Wind'});
  });
}
