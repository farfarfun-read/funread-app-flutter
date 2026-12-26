import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/import_files.dart';

void main() {
  testWidgets('folders, selected files and existing remote books dispatch distinct actions', (tester) async {
    const channel = MethodChannel('funread/importFiles');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'folder': pixel, 'book': pixel, 'accent': 0xff0000ff, 'primary': 0xff000000,
          'local': true, 'elevation': 2, 'bottom': 0xffffffff, 'bottomText': 0xff000000,
          'disabled': 0xffcccccc, 'hint': '筛选', 'empty': '空目录',
          'actionIcon': pixel, 'sortIcon': pixel, 'primaryAction': 1, 'actionLabel': '选择目录',
          'sortActions': {2: '名称', 3: '大小'}, 'actions': {4: '扫描'},
          'labels': {'parent': '上级', 'sort': '排序', 'overflow': '选项', 'clear': '清空',
            'add': 'Add to Bookshelf', 'inverse': '反选', 'more': '更多', 'delete': '删除'},
          'background': 0xffffffff, 'text': 0xff000000, 'secondary': 0xff555555};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ImportFilesPanel()));
    await tester.pumpAndSettle();
    Future<void> send(String method, Object data) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, data)), null);
      await tester.pumpAndSettle();
    }
    const empty = {'enabled': false, 'all': false, 'count': '全选（0/1）'};
    await send('rows', {...empty, 'revision': 7, 'items': [
      {'name': '目录', 'folder': true, 'book': false},
      for (final name in ['读过😀.txt', '新书.txt'])
        {'name': name, 'folder': false, 'book': name.startsWith('读'), 'reimport': name.startsWith('读'),
          'checked': false, 'type': 'txt', 'size': '42KB', 'date': '2021-01-01'},
    ]});
    expect(tester.getSize(find.descendant(of: find.byType(ListView), matching: find.byType(InkWell)).first).height, 60);
    expect(tester.getSize(find.text('Add to Bookshelf')).width, greaterThanOrEqualTo(110));
    expect(tester.getSize(find.text('txt').last).height, closeTo(19, 1));
    expect(DefaultTextStyle.of(tester.element(find.text('新书.txt'))).style.color, const Color(0xff555555));
    expect(tester.widget<ImageIcon>(find.descendant(of: find.byType(ListView), matching: find.byType(ImageIcon)).first).color, const Color(0xff000000));
    expect(find.text('42KB'), findsNWidgets(2));
    await tester.tap(find.text('目录'));
    await tester.longPress(find.text('读过😀.txt'));
    await tester.tap(find.text('Add to Bookshelf'));
    await tester.tap(find.text('反选'));
    await tester.tap(find.byType(Checkbox).first);
    expect(calls.map((c) => c.method), ['ready', 'tap', 'hold', 'tap']);
    for (var i = 0; i < 3; i++) {
      expect(calls[i + 1].arguments, {'revision': 7, 'index': i});
    }
    await tester.tap(find.text('全选（0/1）'));
    expect(calls.last.arguments, {'revision': 7, 'value': true});
    await send('checked', {'revision': 8, 'indices': [2], 'enabled': true, 'all': true, 'count': '取消全选（1/1）'});
    await send('rows', {...empty, 'revision': 7, 'items': []});
    await send('checked', {...empty, 'revision': 6, 'indices': []});
    expect(find.text('新书.txt'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).every((item) => item.value!), isTrue);
    await tester.tap(find.text('反选'));
    await tester.tap(find.text('Add to Bookshelf'));
    await tester.tap(find.text('取消全选（1/1）'));
    expect(calls.last.arguments, {'revision': 8, 'value': false});
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await send('rows', {...empty, 'revision': 9, 'items': []});
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.skip(4).map((c) => c.method), ['all', 'inverse', 'add', 'all', 'delete']);
    expect(calls.last.arguments, {'revision': 8});
    expect(find.byType(Checkbox), findsOneWidget);
    calls.clear();
    await send('state', {'path': 'Books/', 'parent': false, 'sort': 2, 'empty': true});
    expect(find.text('Books/'), findsOneWidget);
    expect(find.text('空目录'), findsOneWidget);
    await tester.tap(find.text('上级'));
    expect(calls, isEmpty);
    await send('state', {'path': 'Books/CI/', 'parent': true, 'sort': 2});
    await tester.tap(find.text('上级'));
    await tester.enterText(find.byType(TextField), 'CI');
    await tester.pump();
    await tester.tap(find.byTooltip('清空'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('选择目录'));
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckedPopupMenuItem<int>>(find.byType(CheckedPopupMenuItem<int>).first).checked, isTrue);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '大小'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('扫描'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['parent', 'filter', 'filter', 'item', 'item', 'item']);
    expect(calls.map((c) => c.arguments), [null, 'CI', '', 1, 3, 4]);
  });
}
