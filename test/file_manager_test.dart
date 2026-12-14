import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/file_manager.dart';

void main() {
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
