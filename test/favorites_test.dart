import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/favorites.dart';
import 'package:funread_app_flutter/reader_form.dart';

import 'store.dart';

void main() {
  final rows = [
    {'title': 'New', 'origin': 'a', 'group': 'B', 'link': '1'},
    {'title': 'Other', 'origin': 'b', 'group': 'A', 'link': '1'},
    {'title': 'Old', 'origin': 'a', 'group': 'B', 'link': '2'},
  ];
  int store() => testStore('rssStars', [
    for (final (index, row) in rows.indexed.toList().reversed)
      [row['origin'], '', row['title'], 100 - index, row['link'], null, null, null, null, row['group'], null],
  ]);
  test('Rust preserves newest-first order inside sorted favorite groups', () {
    final groups = favoriteGroups(store());
    expect(groups.keys, ['A', 'B']);
    expect(groups['B'].map((item) => item['title']), ['New', 'Old']);
    expect(favoriteGroups(testStore('rssStars', [])), isEmpty);
  });

  test('favorite updates only replace nonblank Kotlin fields and preserve spaces', () {
    const old = {'title': 'News', 'group': '雪'};
    for (final blank in ['', '\t\n', '\u001c\u001f', '\u00a0\u202f\u3000']) {
      expect(favoriteEdit(old, {'title': blank, 'group': blank}), old);
      expect(favoriteEdit(old, {'title': blank, 'group': ' 书 😀 '}),
        {'title': 'News', 'group': ' 书 😀 '});
    }
    expect(favoriteEdit(old, {'title': '\u0085', 'group': '\ufeff'}),
      {'title': '\u0085', 'group': '\ufeff'});
  });

  testWidgets('RSS favorite editor sends only confirmed edits and allows cancellation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('funread/favoriteEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'card': 0xfffafafa, 'primary': 0xff228822,
          'accent': 0xff228822, 'text': 0xff222222, 'title': 'Old', 'group': 'News',
          'labels': {'favorite': '收藏', 'title': '标题', 'groupName': '分组',
            'delete': '删除', 'cancel': '取消', 'ok': '确定'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final action in {'取消': 'cancel', '确定': 'save', '删除': 'delete', 'outside': 'cancel'}.entries) {
      calls.clear();
      await tester.pumpWidget(MaterialApp(home: ReaderForm.favorite(key: ValueKey(action.key))));
      await tester.pumpAndSettle();
      expect(find.text('Old'), findsOneWidget);
      expect(find.text('News'), findsOneWidget);
      final fields = find.byType(TextFormField);
      expect(tester.getTopLeft(fields.last).dy - tester.getTopLeft(fields.first).dy, 60);
      for (final field in fields.evaluate()) {
        final rect = tester.getRect(find.byWidget(field.widget));
        expect(rect.left, 36);
        expect(rect.right, 284);
      }
      await tester.enterText(find.byType(TextFormField).first, ' 新的标题 ');
      await tester.enterText(find.byType(TextFormField).last, '\u3000');
      if (action.key == 'outside') {
        await tester.tapAt(const Offset(8, 8));
      } else {
        await tester.tap(find.text(action.key));
      }
      await tester.pumpAndSettle();
      expect(calls.single.method, action.value);
      expect(calls.single.arguments, action.value == 'save' ? {'title': ' 新的标题 ', 'group': '\u3000'} : null);
    }
  });

  testWidgets('switch favorites, open articles and confirm scoped deletion', (tester) async {
    final handle = store();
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
      if (call.method == 'store') return handle;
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
