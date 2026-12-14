import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/file_manager.dart';

void main() {
  testWidgets('manual input keeps spaces and cancel does not submit a directory', (tester) async {
    const channel = MethodChannel('funread/fileActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'title': '手动输入', 'manual': true, 'items': [],
          'labels': {'hint': '路径', 'ok': '确定', 'cancel': '取消'},
          'accent': 0xff0000ff, 'card': 0xffffffff, 'primary': 0xff000000, 'background': 0xffffffff, 'text': 0xff000000};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 304, height: 150, child: FileActionsPanel()))));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(TextField)).width, 264);
    const path = '/storage/emulated/0/书 目录 ';
    await tester.enterText(find.byType(TextField), path);
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(calls.single.method, 'confirm');
    expect(calls.single.arguments, path);
    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(calls.last.method, 'cancel');
    expect(calls.last.arguments, isNull);
  });

  testWidgets('file action titles keep their original indices even when duplicated', (tester) async {
    const channel = MethodChannel('funread/fileActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final selected = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'title': '选择文件', 'items': ['系统', '应用', '系统'],
          'accent': 0xff0000ff, 'card': 0xffffffff, 'primary': 0xff000000, 'background': 0xffffffff, 'text': 0xff000000};
      }
      selected.add(call.arguments as int);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Material(child: Center(
      child: SizedBox(width: 320, height: 206, child: FileActionsPanel())))));
    await tester.pumpAndSettle();
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('系统'), findsNWidgets(2));
    await tester.tap(find.text('系统').last);
    await tester.pump();
    expect(selected, [2]);
  });

  testWidgets('picker skips disabled files and forgets the selection on navigation', (tester) async {
    const channel = MethodChannel('funread/filePicker');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'arrow': pixel, 'file': pixel, 'folder': pixel, 'create': pixel, 'title': '选择文件',
          'labels': {'create': '新建', 'ok': '确定', 'cancel': '取消'}, 'card': 0xffffffff,
          'primary': 0xff000000, 'background': 0xffffffff, 'text': 0xff000000, 'secondary': 0xa6000000, 'disabled': 0xff888888,
          'accent': 0xff4455ff};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: FileManagerScreen(picker: true)));
    await tester.pump();
    Future<void> send(int revision) async {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('rows', {
        'revision': revision, 'path': [], 'items': [
          {'icon': 'folder', 'name': '目录'},
          {'icon': 'file', 'name': 'book.txt', 'enabled': true},
          {'icon': 'file', 'name': 'book.zip', 'enabled': false},
        ],
      })), null);
      await tester.pumpAndSettle();
    }
    await send(1);
    await tester.tap(find.text('book.txt'));
    await tester.pumpAndSettle();
    final label = find.text('book.txt');
    expect(tester.widget<Text>(label).style!.color, Colors.black);
    final row = find.ancestor(of: label, matching: find.byType(DecoratedBox)).first;
    expect(tester.getSize(row).height, 34);
    final border = tester.widget<DecoratedBox>(row).decoration as BoxDecoration;
    expect(border.color, isNull);
    expect(border.border, Border.all(color: const Color(0xa6000000)));
    await tester.tap(find.text('book.zip'));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'confirm');
    expect(calls.last.arguments, {'revision': 1, 'index': 1});
    await tester.tap(find.text('目录'));
    await tester.pump();
    expect(calls.last.method, 'open');
    await send(2);
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(calls.last.arguments, {'revision': 2, 'index': null});
    await tester.tap(find.byTooltip('新建'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '子目录');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('确定')));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'create');
    expect(calls.last.arguments['name'], '子目录');
  });

  testWidgets('filter retains original row identity across open, delete and path navigation', (tester) async {
    const channel = MethodChannel('funread/fileManager');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'arrow': pixel, 'file': pixel, 'up': pixel, 'folder': pixel, 'hint': '筛选',
          'labels': {'clear': '清空', 'delete': '删除'}, 'card': 0xffffffff, 'primary': 0xff000000,
          'background': 0xffffffff, 'text': 0xff000000};
      }
      calls.add(call);
      if (call.method == 'open') return null;
      return {'revision': calls.length, 'path': ['文件夹'], 'items': [
        {'icon': 'up', 'name': '文件夹'},
        {'icon': 'folder', 'name': '目录'},
        {'icon': 'file', 'name': '10.txt'},
        if (call.method != 'delete') {'icon': 'file', 'name': '2.txt'},
      ]};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: FileManagerScreen()));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('10.txt')).dy, lessThan(tester.getTopLeft(find.text('2.txt')).dy));
    await tester.enterText(find.byType(TextField), '2');
    await tester.pumpAndSettle();
    expect(find.text('10.txt'), findsNothing);
    await tester.tap(find.text('2.txt'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'revision': 1, 'index': 3});
    await tester.longPress(find.text('2.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments, {'revision': 1, 'index': 3});
    expect(find.text('2.txt'), findsNothing);
    expect(find.text('10.txt'), findsOneWidget);
    await tester.tap(find.text('..'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'revision': 3, 'index': 0});
    await tester.tap(find.text('root'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'path');
    expect(calls.last.arguments, {'revision': 3, 'index': 0});
  });
}
