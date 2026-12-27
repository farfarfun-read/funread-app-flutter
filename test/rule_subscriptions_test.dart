import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/rule_subscriptions.dart';

import 'store.dart';
import 'package:funread_app_flutter/api.dart';

void main() {
  testWidgets('subscription import, edit, add, reorder and delete use stable ids', (tester) async {
    final changes = StreamController<Set<String>>.broadcast();
    addTearDown(changes.close);
    final actions = <MethodCall>[];
    var reject = true;
    final rows = [
      {'id': 9000000000, 'name': 'Novels', 'type': 0, 'url': 'https://example.invalid/1'},
      {'id': 12, 'name': 'News', 'type': 1, 'url': 'https://example.invalid/2'},
    ];
    int store() => testStore('ruleSubs', [
      for (final (index, row) in rows.indexed) [row['id'], row['name'], row['url'], row['type'], index, false, 0],
    ]);
    var handle = store();
    Future<void> waitForOrder() async {
      // Flush the optimistic move before comparing it to the persisted order.
      await tester.pump();
      bool ready() {
        final a = find.text(rows.first['name'] as String), b = find.text(rows.last['name'] as String);
        return a.evaluate().isNotEmpty &&
            b.evaluate().isNotEmpty &&
            tester.getTopLeft(a).dy < tester.getTopLeft(b).dy;
      }

      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: RuleSubscriptionsScreen(
          colors: const {
            'background': 0xffffffff,
            'primary': 0xff000000,
            'accent': 0xff444444,
            'text': 0xff222222,
            'secondary': 0xff666666,
          },
          load: () async => storedRows((handle, 'ruleSubs')),
          changes: changes.stream,
          open: (row) async => actions.add(MethodCall('open', {'id': row['id'], 'before': row})),
          delete: (row) async => actions.add(MethodCall('delete', {'id': row['id'], 'before': row})),
          move: (order, id, target) async =>
              actions.add(MethodCall('move', {'order': order, 'id': id, 'target': target})),
          save: (row, name, url, type) async {
            actions.add(
              MethodCall('save', {'id': row?['id'], 'before': ?row, 'name': name, 'url': url, 'type': type}),
            );
            if (reject) throw const FormatException('Already exists');
          },
        ),
      ),
    );
    await waitForOrder();
    expect(tester.getTopLeft(find.text('News')).dy - tester.getTopLeft(find.text('Novels')).dy, 77);
    expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
    await tester.tap(find.text('News'));
    await tester.pump();
    expect(actions.single.method, 'open');
    expect(actions.single.arguments, {'id': 12, 'before': rows.last});
    await tester.tap(find.byTooltip('编辑').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '雪😀');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('Already exists'), findsOneWidget);
    expect(find.text('雪😀'), findsOneWidget);
    reject = false;
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(actions.last.arguments, {
      'id': 9000000000,
      'before': rows.first,
      'type': 0,
      'name': '雪😀',
      'url': rows.first['url'],
    });
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换规则').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'local');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(actions.last.arguments, {'id': null, 'type': 2, 'name': '', 'url': 'local'});
    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderStart!(0);
    final before = actions.length;
    rows.insert(0, rows.removeLast());
    handle = store();
    changes.add({'ruleSubs'});
    await waitForOrder();
    list.onReorderItem!(0, 1);
    expect(actions.length, before);
    rows.insert(0, rows.removeLast());
    handle = store();
    changes.add({'ruleSubs'});
    await waitForOrder();
    list.onReorderStart!(0);
    list.onReorderItem!(0, 1);
    await waitForOrder();
    expect(actions.last.method, 'move');
    expect(actions.last.arguments, {
      'id': 9000000000,
      'target': 12,
      'order': [9000000000, 12],
    });
    await tester.tap(find.byTooltip('更多').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'delete');
    expect(actions.last.arguments, {'id': 12, 'before': rows.last});
  });
}
