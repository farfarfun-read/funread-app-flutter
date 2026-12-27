import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/rule_edit.dart';
import 'package:funread_app_flutter/rule_list.dart';

import 'store.dart';

Future<void> waitForList(WidgetTester tester) async {
  for (var i = 0; i < 100 && find.byType(ReorderableListView).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Map snapshot(List<Map> rows, {bool picker = false}) => {
  'revision': 5, 'direction': 0, 'books': false, 'picker': picker, 'filtered': false,
  'rows': [for (final (i, row) in rows.indexed) {...row, 'order': i * 10}],
};

void main() {
  test('drag handles source direction, filtered ties, books and pickers', () {
    final rows = [
      for (final (i, value) in [10, 8, 8, -5].indexed) {'id': 'id$i', 'order': value},
    ];
    final data = snapshot([]);
    expect(ruleMove({...data, 'direction': -1}, rows, 2, 0)['orders'],
        {'id0': -1, 'id1': -2, 'id2': 0, 'id3': -3});
    expect(ruleMove({...data, 'filtered': true}, rows, 1, 2),
        {'revision': 5, 'direction': 0, 'renumber': true, 'orders': {}});
    expect(ruleMove({...data, 'filtered': true}, rows, 1, 3)['orders'], {'id3': 8, 'id1': -5});
    expect(ruleMove({...data, 'books': true}, rows, 1, 2)['orders'],
        {'id0': 1, 'id1': 2, 'id2': 3, 'id3': 4});
    expect(ruleMove({...data, 'picker': true}, rows, 1, 2)['orders'],
        {'id0': 1, 'id1': 3, 'id2': 2, 'id3': 4});
  });

  test('the two rule views export their native fields without losing signed IDs', () {
    final store = testStore('txtTocRules', [
      [-9223372036854775808, '雪', '^A', null, 3, true],
      [42, '雪', '^B', 'B', -2, false],
    ]);
    final rows = storedRows((store, 'txtTocRules'));
    expect(rows.first['id'], '42');
    expect(jsonDecode(utf8.decode(exportRules(rows, true))), [
      {'id': 42, 'name': '雪', 'rule': '^B', 'example': 'B', 'serialNumber': -2, 'enable': false},
      {'id': -9223372036854775808, 'name': '雪', 'rule': '^A', 'serialNumber': 3, 'enable': true},
    ]);
    final dict = testStore('dictRules', [['雪', 'u', 'r', true, 2]]);
    expect(jsonDecode(utf8.decode(exportRules(storedRows((dict, 'dictRules')), false))), [
      {'name': '雪', 'urlRule': 'u', 'showRule': 'r', 'enabled': true, 'sortNumber': 2},
    ]);
  });

  for (final picker in [false, true]) {
    testWidgets('stored rules preserve database identity and selection (picker $picker)', (tester) async {
      const channel = MethodChannel('funread/rules');
      final messenger = tester.binding.defaultBinaryMessenger;
      final store = testStore('txtTocRules', [
        [1, 'First', 'same', null, 1, true], [2, 'Second', 'same', null, 2, true],
        [3, 'Next', 'other', null, 3, false],
      ]);
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff111111, 'accent': 0xff007744, 'text': 0xff222222,
            'bottom': 0xffffffff, 'bottomText': 0xff444444, 'disabled': 0xff555555, 'elevation': 1,
            'edit': pixel, 'delete': pixel, 'secondary': 0xff444444, 'toc': true, 'picker': picker,
            'ruleTitle': 'TXT', 'addRule': 0, 'overflow': 'Options', 'ruleActions': {0: 'New'}, 'menu': {},
            'stored': 'txtTocRules', 'hasRegex': true, 'regex': 'same',
            'labels': {'all': r'All %1$d/%2$d', 'clearAll': r'Clear %1$d/%2$d', 'edit': 'Edit',
              'delete': 'Delete', 'more': 'More', 'ok': 'OK', 'cancel': 'Cancel', 'enable': 'Enabled',
              'inverse': 'Inverse', 'main': 'Remove'},
          };
        }
        if (call.method == 'store') return store;
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
      await waitForList(tester);
      await tester.pumpAndSettle();
      if (picker) {
        expect(calls.single.arguments, {'name': 'Second'});
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        expect(calls.last.arguments, {'rule': 'other'});
      } else {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('All 1/3'), findsOneWidget);
        await tester.tap(find.text('Inverse'));
        await tester.pumpAndSettle();
        expect(find.text('All 2/3'), findsOneWidget);
        await tester.tap(find.text('Remove'));
        expect(calls.last.arguments, {'change': {'action': 'delete', 'ids': ['1', '2']}});
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('replacement selections survive a filter and reject a reused signed id', (tester) async {
    const channel = MethodChannel('funread/rules');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    const id = -9007199254740993;
    int open(String pattern) => testStore('replace_rules', [
      [id, 'Rule', 'A', pattern, '', null, false, true, null, false, true, 3000, -2],
      [-1, 'Other', null, 'b', '', null, false, true, null, true, true, 3000, 1],
    ]);
    var store = open('a');
    final second = open('changed');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff111111, 'accent': 0xff007744, 'text': 0xff222222,
          'bottom': 0xffffffff, 'bottomText': 0xff444444, 'disabled': 0xff555555, 'elevation': 1,
          'edit': pixel, 'delete': pixel, 'secondary': 0xff444444, 'hint': 'Search',
          'stored': 'replace_rules', 'overflow': 'Options', 'ruleActions': {0: 'New'},
          'menu': {0: 'Activate', 2: 'Export', 3: 'Pin'}, 'groupLabel': 'Groups',
          'groupActions': {6: 'Manage', 7: 'Ungrouped'}, 'groupIcon': pixel,
          'labels': {'all': r'All %1$d/%2$d', 'clearAll': r'Clear %1$d/%2$d', 'edit': 'Edit',
            'delete': 'Delete', 'more': 'More', 'enable': 'Enabled', 'clear': 'Clear',
            'top': 'Top', 'bottom': 'Bottom', 'inverse': 'Inverse', 'main': 'Remove', 'noGroup': 'Ungrouped'},
        };
      }
      if (call.method == 'store') return store;
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
    await waitForRows(tester, 'Rule (A)', 1);
    await tester.tap(find.text('Rule (A)'));
    await tester.pump();
    expect(find.text('All 1/2'), findsOneWidget);
    await tester.tap(find.byTooltip('Groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ungrouped'));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'All 0/1', 1);
    expect(find.text('Rule (A)'), findsNothing);
    await tester.tap(find.byTooltip('Edit'));
    expect(calls.last.arguments, {'id': '-1'});
    await tester.enterText(find.byType(TextField), 'group:A');
    await waitForRows(tester, 'Clear 1/1', 1);
    await tester.tap(find.byTooltip('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    final change = calls.last.arguments['change'] as Map;
    expect(change['action'], 'top');
    expect(change['batch'], true);
    expect(change['rows'].single['id'], id);
    await tester.tap(find.text('Remove'));
    expect(calls.last.arguments['change']['action'], 'delete');
    expect(calls.last.arguments['change']['rows'].single['pattern'], 'a');
    store = second;
    unawaited(messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('reload')), (_) {}));
    await waitForRows(tester, 'All 0/1', 1);
    expect(find.text('Rule (A)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('source filter handles typed, dynamic and built-in groups', (tester) async {
    const channel = MethodChannel('funread/rules');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    Future<void> notify(String method, Object? value) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)), null);
    }
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000,
          'labels': {'clear': 'Clear', 'cancel': 'Cancel'}, 'hint': 'Filter', 'overflow': 'More',
          'sortLabel': 'Sort', 'sortActions': {6: 'Manual', 7: 'Name'},
          'sortIcon': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'groupIcon': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'groupLabel': 'Group', 'groupActions': {2: 'Enabled'}, 'ruleActions': {4: 'Import'},
        };
      }
      if (call.method == 'ready') {
        await notify('groups', ['雪:南']);
        return snapshot([]);
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
    await waitForList(tester);
    await tester.pumpAndSettle();
    Future<void> menu(String label, String item) async {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField), 'CI');
    expect(calls.single.arguments, {'query': 'CI'});
    await menu('Group', '雪:南');
    expect(calls.last.arguments, {'query': 'group:雪:南'});
    expect(find.text('group:雪:南'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    expect(calls.last.arguments, {'query': ''});
    await menu('Group', 'Enabled');
    expect(calls.last.arguments, {'item': 2});
    await notify('filter', 'Enabled');
    await tester.pumpAndSettle();
    expect(find.text('Enabled'), findsOneWidget);
    expect(calls, hasLength(4));
    await menu('More', 'Import');
    expect(calls.last.arguments, {'item': 4});
    await notify('checked', [6]);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    final sorting = tester.widgetList<CheckedPopupMenuItem<int>>(find.byType(CheckedPopupMenuItem<int>));
    expect(sorting.where((item) => item.checked).map((item) => item.value), [6]);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, 'Name'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'item': 7});
    await notify('checking', 'Checking 1/3');
    await tester.pumpAndSettle();
    await notify('checking', 'Checking 2/3');
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Checking 1/3'), findsNothing);
    expect(find.text('Checking 2/3'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(calls.last.method, 'stopCheck');
    await notify('checking', null);
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('batch actions apply to the visible revision and only send changed slots', (tester) async {
    const channel = MethodChannel('funread/rules');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    Map data() => snapshot([
      for (final name in ['A', 'B', 'C'])
        {'name': name, 'author': '', 'id': name, 'origin': 'CI', 'groups': 'X', 'selected': false},
    ]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'text': 0xff111111, 'secondary': 0xff444444, 'bottom': 0xffffffff,
          'bottomText': 0xff111111, 'disabled': 0xff777777, 'elevation': 2, 'books': true,
          'labels': {'inverse': '反选', 'main': '删除', 'more': '更多', 'delete': '移除', 'assign': '组',
            'all': r'全选（%1$d/%2$d）', 'clearAll': r'取消全选（%1$d/%2$d）'},
          'menu': {23: '启用所选', 41: '停用所选'},
        };
      }
      if (call.method == 'ready') return data();
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    expect(calls, isEmpty);
    await tester.tap(find.text('全选（0/3）'));
    await tester.pump();
    expect(calls.single.arguments, {'revision': 5, 'checked': [0, 1, 2], 'unchecked': []});
    // This update was sent before Android saw the tap. It only changes group labels.
    final grouped = data();
    grouped['rows'][1]['groups'] = 'Y';
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('rows', {...grouped, 'revision': 6, 'firstSelectionRevision': 5})), null);
    await tester.pump();
    expect(find.text('取消全选（3/3）'), findsOneWidget);
    await tester.tap(find.text('反选'));
    await tester.pump();
    expect(calls.last.arguments, {'revision': 6, 'checked': [], 'unchecked': [0, 1, 2]});
    await tester.tap(find.text('A'));
    await tester.tap(find.text('C'));
    await tester.pump();
    expect(find.text('全选（2/3）'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('interval', 6)), null);
    await tester.pump();
    expect(calls.last.arguments, {'revision': 6, 'checked': [1], 'unchecked': []});
    expect(find.text('取消全选（3/3）'), findsOneWidget);
    await tester.tap(find.text('删除'));
    expect(calls.last.arguments, {'revision': 6, 'action': 'main'});
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    final before = calls.length;
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('rows', {...data(), 'revision': 7, 'firstSelectionRevision': 7})), null);
    await tester.pump();
    await tester.tap(find.text('停用所选'));
    await tester.pumpAndSettle();
    expect(calls, hasLength(before));
    expect(find.text('全选（0/3）'), findsOneWidget);
  });

  for (final select in [true, false]) {
    testWidgets('book groups edit and reorder by id (select=$select)', (tester) async {
      const channel = MethodChannel('funread/rules');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      const id = '4611686018427387904';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
            'text': 0xff111111, 'secondary': 0xff444444, 'labels': {'edit': 'Edit', 'ok': 'OK', 'cancel': 'Cancel'},
            'picker': true, 'groupSelect': select, 'ruleTitle': 'Group management',
            'addRule': 42, 'ruleActions': {42: 'New group'},
          };
        }
        if (call.method == 'ready') {
          return snapshot([
            {'id': '1', 'name': '雪', 'enabled': false, 'selected': false},
            {'id': id, 'name': '雪', 'enabled': true, 'selected': false},
          ], picker: true);
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Group management')).dx, 16);
      expect(find.byType(Checkbox), findsNWidgets(select ? 2 : 0));
      await tester.tap(select ? find.text('雪').last : find.byType(Switch).last);
      expect(calls.single.method, 'enable');
      expect(calls.single.arguments, {'id': id, 'enabled': false});
      await tester.tap(find.text('Edit').first);
      expect(calls.last.method, 'edit');
      expect(calls.last.arguments, {'id': '1'});
      tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(1, 0);
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'revision': 5, 'direction': 0, 'renumber': false, 'orders': {'1': 2, id: 1}});
      expect(find.text('Cancel'), select ? findsOneWidget : findsNothing);
      await tester.tap(find.byTooltip('New group'));
      expect(calls.last.method, 'ruleAction');
      expect(calls.last.arguments, {'item': 42});
      await tester.tap(find.text('OK'));
      expect(calls.last.method, 'acceptRule');
    });
  }

  testWidgets('bookshelf management keeps actions on the matching URL', (tester) async {
    const channel = MethodChannel('funread/rules');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'text': 0xff111111, 'secondary': 0xff444444, 'books': true,
          'labels': {'assign': 'Group', 'noGroup': 'None', 'delete': 'Delete'},
          'hint': 'Shelf', 'overflow': 'More', 'groupLabel': 'Groups',
          'groupIcon': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'groupActions': {5: 'Manage'}, 'ruleActions': {9: 'Open title'}, 'checkable': [9],
        };
      }
      if (call.method == 'ready') {
        return snapshot([
          for (final key in ['first', 'second'])
            {'name': '同名', 'author': key, 'id': key, 'origin': 'CI', 'selected': false,
              'openTitle': key == 'first', 'groups': key == 'first' ? 'A,B' : '', 'drag': true},
        ]);
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
    await waitForList(tester);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('shelfGroups', {
        '1': 'Same', '4611686018427387904': 'Same',
      })), null);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Same').last);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'shelfGroup');
    expect(calls.single.arguments, {'id': '4611686018427387904'});
    expect(find.text('CI  A,B'), findsOneWidget);
    expect(find.text('CI  None'), findsOneWidget);
    await tester.tap(find.text('同名').first);
    expect(calls.last.method, 'open');
    await tester.tap(find.text('同名').last);
    expect(calls.last.arguments, {'revision': 5, 'checked': [1], 'unchecked': []});
    await tester.tap(find.text('Group').last);
    expect(calls.last.method, 'assign');
    expect(calls.last.arguments['id'], 'second');
    await tester.tap(find.text('Delete').first);
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments['id'], 'first');
  });

  for (final mode in ['dict', 'toc', 'picker', 'sources']) {
    final picker = mode == 'picker', source = mode == 'sources';
    final toc = mode == 'toc' || picker;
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
              'more': 'More', 'top': 'Top', 'bottom': 'Bottom', 'login': 'Login', 'search': 'Search',
              'debug': 'Debug', 'enableExplore': 'Enable explore', 'disableExplore': 'Disable explore',
              'exploreOn': 'On', 'exploreOff': 'Off', 'ok': 'OK', 'cancel': 'Cancel'},
            if (picker) ...{
              'ruleTitle': 'TXT', 'addRule': 7, 'overflow': 'Options',
              'ruleActions': {7: 'New', 9: 'Import', 10: 'Help'},
            },
            'edit': pixel, 'delete': pixel, 'secondary': 0xff444444, 'toc': toc, 'picker': picker,
          };
        }
        if (call.method == 'ready') {
          if (source) {
            return snapshot([
              {'id': 'a', 'name': 'Same', 'enabled': true, 'selected': false, 'manual': true,
                'drag': false, 'host': 'same.org', 'explore': true, 'login': true},
              {'id': 'b', 'name': 'Same', 'enabled': false, 'selected': false, 'manual': false,
                'drag': false, 'login': false},
              {'id': 'rss', 'name': 'Feed', 'enabled': true, 'selected': false, 'manual': true},
            ]);
          }
          if (toc) {
            return snapshot([
              {'id': '-8', 'name': 'Same', 'enabled': true, 'selected': false, 'example': '第一章'},
              {'id': '9223372036854775807', 'name': 'Same', 'enabled': true, 'selected': false},
            ]);
          }
          return snapshot([
            {'id': '雪', 'name': '雪', 'enabled': true, 'selected': false},
            {'id': 'Rain', 'name': 'Rain', 'enabled': false, 'selected': true},
            {'id': 'Wind', 'name': 'Wind', 'enabled': true, 'selected': false},
          ]);
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: RuleListScreen()));
      await waitForList(tester);
      final icons = find.descendant(of: find.byType(ImageIcon), matching: find.byType(RawImage));
      expect(icons, findsWidgets);
      expect(tester.widgetList<RawImage>(icons).every((icon) => icon.image != null), isTrue);
      await tester.pumpAndSettle();
      if (source) {
        expect(find.text('same.org'), findsOneWidget);
        tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 1);
        expect(calls, isEmpty);
        await tester.tap(find.byTooltip('More').last);
        await tester.pumpAndSettle();
        expect(find.text('Search'), findsNothing);
        expect(find.text('Debug'), findsNothing);
        await tester.tap(find.text('Bottom'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'bottom');
        expect(calls.last.arguments, {'id': 'rss'});
        await tester.tap(find.byTooltip('More').at(1));
        await tester.pumpAndSettle();
        for (final hidden in ['Login', 'Top', 'Bottom', 'Enable explore', 'Disable explore']) {
          expect(find.text(hidden), findsNothing);
        }
        await tester.tap(find.text('Debug'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'debug');
        expect(calls.last.arguments, {'id': 'b'});
        await tester.tap(find.byTooltip('More').first);
        await tester.pumpAndSettle();
        expect(find.text('Login'), findsOneWidget);
        expect(find.text('Top'), findsOneWidget);
        await tester.tap(find.text('Disable explore'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'disableExplore');
        expect(calls.last.arguments, {'id': 'a'});
        Future<void> update(String method, Object data) async {
          await messenger.handlePlatformMessage(channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, data)), (_) {});
          await tester.pump();
        }
        await tester.tap(find.text('Same').last);
        await tester.pump();
        expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, true);
        await update('messages', {'a': ['校验中', true]});
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await update('messages', {'a': ['校验成功', false]});
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('校验成功'), findsOneWidget);
        await update('messages', {'a': null});
        expect(find.text('校验成功'), findsNothing);
        final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
        list.onReorderStart!(2);
        await tester.tap(find.byTooltip('More').last);
        await tester.pumpAndSettle();
        final before = calls.length;
        await update('rows', snapshot([
          {'id': 'a', 'name': 'New', 'selected': false, 'enabled': false, 'manual': true},
          {'id': 'b', 'name': 'Other', 'selected': false, 'enabled': true, 'manual': true},
          {'id': 'rss', 'name': 'Changed', 'selected': false, 'enabled': true, 'manual': true},
        ]));
        list.onReorderItem!(2, 0);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(calls, hasLength(before));
        return;
      }
      if (picker) {
        expect(find.byType(Radio<String>), findsNWidgets(2));
        expect(find.byType(Checkbox), findsNothing);
        await tester.tap(find.text('Same').last);
        expect(calls.last.method, 'choose');
        expect(calls.last.arguments, {'id': '9223372036854775807'});
        await tester.tap(find.byTooltip('Delete').first);
        expect(calls.last.method, 'delete');
        expect(calls.last.arguments, {'id': '-8'});
        await tester.tap(find.byTooltip('New'));
        expect(calls.last.arguments, {'item': 7});
        await tester.tap(find.byTooltip('Options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();
        expect(calls.last.method, 'ruleAction');
        expect(calls.last.arguments, {'item': 9});
        await tester.tap(find.text('OK'));
        expect(calls.last.method, 'acceptRule');
        await tester.tap(find.text('Cancel'));
        expect(calls.last.method, 'cancelRule');
        return;
      }
      if (toc) {
        expect(find.text('第一章'), findsOneWidget);
        await tester.tap(find.text('Same').last);
        expect(calls.last.arguments, {'revision': 5, 'checked': [1], 'unchecked': []});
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
      expect(calls.last.arguments, {'revision': 5, 'checked': [], 'unchecked': [1]});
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
      expect(calls.last.arguments, {'revision': 5, 'checked': [1, 2], 'unchecked': []});
      await gesture.moveTo(start);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'revision': 5, 'checked': [], 'unchecked': [2, 1]});
      tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 2);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'move');
      expect(calls.last.arguments, {'revision': 5, 'direction': 0, 'renumber': false, 'orders': {'雪': 20, 'Rain': 0, 'Wind': 10}});
    });
  }
}
