import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/core.dart';
import 'package:funread_app_flutter/favorites.dart';

void main() {
  final rows = [
    {'title': 'New', 'origin': 'a', 'group': 'B', 'link': '1'},
    {'title': 'Other', 'origin': 'b', 'group': 'A', 'link': '1'},
    {'title': 'Old', 'origin': 'a', 'group': 'B', 'link': '2'},
  ];
  test('Rust preserves newest-first order inside sorted favorite groups', () {
    final groups = favoriteGroups(jsonEncode(rows));
    expect(groups.keys, ['A', 'B']);
    expect(groups['B'].map((item) => item['title']), ['New', 'Old']);
    expect(favoriteGroups('[]'), isEmpty);
  });

  testWidgets('switch favorites, open articles and confirm scoped deletion', (tester) async {
    const channel = MethodChannel('funread/favorites');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff228822, 'accent': 0xff228822,
          'text': 0xff222222, 'secondary': 0xff444444,
          'labels': {
            'title': '收藏夹', 'group': '分组', 'prompt': '提醒', 'confirm': '是否确认删除？',
            'yes': '是', 'no': '否', 'deleteGroup': '删除当前分组', 'deleteAll': '删除全部',
          },
        };
      }
      if (call.method == 'all') return jsonEncode(rows);
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
    await tester.pump();
    for (var i = 0; i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Other'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'open');
    expect(calls.single.arguments['origin'], 'a');
    await tester.longPress(find.text('Old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('否'));
    await tester.pumpAndSettle();
    expect(calls.length, 1);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除当前分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('是'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'deleteGroup');
    expect(calls.last.arguments, 'B');
  });
}
