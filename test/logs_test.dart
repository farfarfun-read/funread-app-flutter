import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/logs.dart';

void main() {
  testWidgets('rich text keeps the toolbar fixed while Flutter renders selectable Markdown', (tester) async {
    const channel = MethodChannel('funread/plainText');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'primary': 0xff222222,
          'title': '帮助', 'labels': {'close': '关闭'}, 'secondary': 0xff555555,
          'markdown': true, 'seconds': 3, 'accent': 0xffcc0011,
          'content': '## Heading\n\n**Bold** 雪😀\n\n| A | B |\n| --- | --- |\n| 甲 | 乙 |'};
      }
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 268, height: 340, child: PlainTextPanel()))));
    await tester.pumpAndSettle();
    expect(find.text('帮助'), findsOneWidget);
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    for (final text in ['Heading', 'Bold', '甲', '乙']) {
      expect(find.textContaining(text, findRichText: true), findsWidgets);
    }
    expect(find.textContaining('**Bold**', findRichText: true), findsNothing);
    expect(tester.getSize(find.byType(AppBar)), const Size(268, 56));
    await tester.tap(find.text('关闭'));
    expect(calls, ['close']);
  });

  testWidgets('formatted HTML opens links through the host', (tester) async {
    const channel = MethodChannel('funread/plainText');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'primary': 0xff222222, 'secondary': 0xff444444,
          'title': 'HTML', 'labels': {'close': '关闭'}, 'markdown': false,
          'content': '<p><b>Formatted</b> 雪</p><p><a href="https://example.org/help">Link</a></p>'};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: PlainTextPanel()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Formatted', findRichText: true), findsWidgets);
    expect(find.textContaining('<b>', findRichText: true), findsNothing);
    final link = find.text('Link', findRichText: true).last;
    await tester.tapAt(tester.getTopLeft(link) + const Offset(6, 8));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'link');
    expect(calls.single.arguments, 'https://example.org/help');
  });

  testWidgets('plain source view keeps literal markup, selection and close action', (tester) async {
    const channel = MethodChannel('funread/plainText');
    const text = '<p>雪😀</p>\n\nhttps://example.org';
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'primary': 0xff000000, 'secondary': 0xff555555,
          'title': 'html', 'units': text.codeUnits.toList(), 'labels': {'close': 'Close'}};
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: PlainTextPanel()));
    await tester.pumpAndSettle();
    expect(find.text('html'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, text);
    await tester.tap(find.text('CLOSE'));
    expect(calls.single.method, 'close');
  });

  testWidgets('text lists preserve link offsets without log actions or automatic resizing', (tester) async {
    const channel = MethodChannel('funread/logs');
    const prefix = '😀 ';
    const link = 'https://example.org/list';
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'secondary': 0xff555555, 'listTitle': 'Text list'};
      }
      if (call.method == 'ready') {
        return [
          {'message': 'First', 'links': []},
          {'message': '$prefix$link', 'links': [[prefix.length, prefix.length + link.length]]},
        ];
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: LogsPanel()));
    await tester.pumpAndSettle();
    expect(find.text('Text list'), findsOneWidget);
    expect(find.byType(SelectionArea), findsNWidgets(2));
    expect(find.byType(TextButton), findsNothing);
    await tester.tapAt(tester.getTopLeft(find.text('$prefix$link')) + const Offset(92, 9));
    expect(calls.single.method, 'link');
    expect(calls.single.arguments, {'row': 1, 'link': 0});
  });

  for (final crash in [false, true]) {
    testWidgets('log selection, links and clearing (crash=$crash)', (tester) async {
      const channel = MethodChannel('funread/logs');
      const message = 'https://example.invalid';
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
            'text': 0xff111111, 'secondary': 0xff555555, 'crash': crash,
            'labels': {'title': 'Log', 'clear': 'Clear'},
          };
        }
        if (call.method == 'ready') {
          if (crash) return [{'message': '错误😀.txt'}];
          return [
            {'time': '09:00', 'message': message, 'error': true, 'links': [[0, message.length]]},
            {'time': '08:00', 'message': 'No exception', 'error': false, 'links': []},
          ];
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: LogsPanel()));
      await tester.pumpAndSettle();
      if (crash) {
        await tester.tap(find.text('错误😀.txt'));
        expect(calls.last.arguments, '错误😀.txt');
      } else {
        await tester.tap(find.text('08:00'));
        expect(calls.last.method, 'height');
        await tester.tap(find.text('09:00'));
        expect(calls.last.arguments, 0);
        await tester.tapAt(tester.getTopLeft(find.text(message)) + const Offset(10, 9));
        expect(calls.last.method, 'link');
        expect(calls.last.arguments, {'row': 0, 'link': 0});
      }
      await tester.tap(find.text('CLEAR'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'clear');
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('rows', [])), null);
      await tester.pumpAndSettle();
      expect(calls.last.arguments, kToolbarHeight.toInt());
    });
  }
}
