import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/servers.dart';

import 'store.dart';

void main() {
  test('legacy server listings keep stable IDs and omit private configuration', () {
    const id = 4611686018427387906;
    for (final ids in [[id, id + 1], [id + 1, id]]) {
      final store = testStore('servers', [
        for (final (i, key) in ids.indexed) [key, 'Duplicate', 'WEBDAV', 'private', i],
      ]);
      expect(storedRows((store, 'servers')), [for (final key in ids) {'id': key, 'name': 'Duplicate'}]);
    }
  });

  testWidgets('remote libraries confirm removal, mask passwords and keep actions tied to names', (tester) async {
    final calls = <String>[];
    Widget panel(List<String> names) => MaterialApp(home: Scaffold(body: ServersPanel(
      names: names,
      open: (name) async => calls.add('open $name'),
      remove: (name) async => calls.add('remove $name'),
      save: (name, url, user, password) async => calls.add('save $name $url $user'),
    )));
    await tester.pumpWidget(panel(['甲', '乙']));
    await tester.tap(find.text('甲'));
    await tester.pumpWidget(panel(['乙', '甲']));
    for (final choice in ['取消', '移除']) {
      await tester.tap(find.byTooltip('删除').last);
      await tester.pumpAndSettle();
      expect(find.text('移除「甲」的连接配置？'), findsOneWidget);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      if (choice == '取消') expect(calls, ['open 甲']);
    }
    expect(calls.last, 'remove 甲');
    await tester.tap(find.byTooltip('添加远程书库'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    expect(tester.widget<TextField>(fields.last).enableIMEPersonalizedLearning, isFalse);
    for (final (index, value) in ['丙', 'https://example.org/', 'user', 'secret'].indexed) {
      await tester.enterText(fields.at(index), value);
    }
    await tester.tap(find.text('验证并保存'));
    await tester.pumpAndSettle();
    expect(calls.last, 'save 丙 https://example.org/ user');
  });
}
