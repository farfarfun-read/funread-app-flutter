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
    await send('rows', {'revision': 7, 'items': [
      {'name': '目录', 'folder': true, 'book': false},
      for (final name in ['读过😀.txt', '新书.txt'])
        {'name': name, 'folder': false, 'book': name.startsWith('读'), 'reimport': name.startsWith('读'),
          'checked': false, 'type': 'txt', 'size': '42KB', 'date': '2021-01-01'},
    ]});
    expect(tester.getSize(find.byType(InkWell).first).height, 60);
    expect(tester.getSize(find.text('txt').last).height, closeTo(19, 1));
    expect(DefaultTextStyle.of(tester.element(find.text('新书.txt'))).style.color, const Color(0xff555555));
    expect(tester.widget<ImageIcon>(find.byType(ImageIcon).first).color, const Color(0xff000000));
    expect(find.text('42KB'), findsNWidgets(2));
    await tester.tap(find.text('目录'));
    await tester.longPress(find.text('读过😀.txt'));
    await tester.tap(find.byType(Checkbox));
    expect(calls.map((c) => c.method), ['ready', 'tap', 'hold', 'tap']);
    for (var i = 0; i < 3; i++) {
      expect(calls[i + 1].arguments, {'revision': 7, 'index': i});
    }
    await send('checked', [2]);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await send('rows', {'revision': 8, 'items': []});
    expect(find.byType(Checkbox), findsNothing);
  });
}
