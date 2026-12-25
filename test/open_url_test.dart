import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/confirmation.dart';

void main() {
  for (final accept in [false, true]) {
    testWidgets('delete original file choice only travels with approval ($accept)', (tester) async {
      const channel = MethodChannel('funread/readerPrompt');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'labels': {'title': 'Delete', 'ok': 'OK', if (!accept) 'cancel': 'NO'},
            'message': 'Remove book?', 'fileLabel': 'Delete original', 'deleteFile': true,
            'background': 0xffffffff, 'text': 0xff000000, 'accent': 0xff334455,
          };
        }
        if (call.method != 'height') calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: ConfirmationPanel('readerPrompt')));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await tester.tap(find.text('Delete original'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(find.text('NO'), findsNWidgets(accept ? 0 : 1));
      await tester.tap(find.text(accept ? 'OK' : 'NO'));
      expect(calls.single.method, accept ? 'ok' : 'cancel');
      expect(calls.single.arguments, accept ? false : null);
    });
  }

  for (final message in ['Change page?', 'Delete?\nCI source 雪', 'Delete?\nA long name\ncontinued']) {
    testWidgets('reader alert fits the message and keeps both actions for $message', (tester) async {
      const channel = MethodChannel('funread/readerPrompt');
      final messenger = tester.binding.defaultBinaryMessenger;
      final actions = <String>[];
      int? height;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'labels': {'title': 'Jump', 'ok': 'YES', 'cancel': 'NO'}, 'message': message,
            'background': 0xfff6f7fb, 'text': 0xff000000, 'accent': 0xff334455};
        }
        if (call.method == 'height') {
          height = call.arguments;
        } else {
          actions.add(call.method);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final expectedHeight = message.split('\n').length > 2 ? 176.0 : 158.0;
      await tester.pumpWidget(MaterialApp(home: Align(alignment: Alignment.topLeft,
        child: SizedBox(width: 304, height: expectedHeight, child: const ConfirmationPanel('readerPrompt')))));
      await tester.pumpAndSettle();
      expect(height, expectedHeight);
      expect(tester.getTopLeft(find.text('Jump')), const Offset(24, 20));
      expect(tester.getTopLeft(find.text(message)), const Offset(24, 56));
      expect(tester.getRect(find.byType(InkWell).first), Rect.fromLTWH(164, expectedHeight - 52, 64, 48));
      expect(tester.getRect(find.byType(InkWell).last), Rect.fromLTWH(228, expectedHeight - 52, 64, 48));
      await tester.tap(find.text('YES'));
      await tester.tap(find.text('NO'));
      expect(actions, ['ok']);
    });
  }

  testWidgets('cloud progress fits three lines in the original compact window', (tester) async {
    const channel = MethodChannel('funread/readerPrompt');
    final messenger = tester.binding.defaultBinaryMessenger;
    int? height;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'cloud': true, 'labels': {'title': 'Cloud', 'ok': 'OK', 'cancel': 'NO'},
          'message': 'Remote\nprogress\nchanged', 'background': 0xfff6f7fb,
          'text': 0xff000000, 'accent': 0xff334455};
      }
      if (call.method == 'height') height = call.arguments;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Align(alignment: Alignment.topLeft,
      child: SizedBox(width: 320, height: 170, child: ConfirmationPanel('readerPrompt')))));
    await tester.pumpAndSettle();
    expect(height, 170);
    expect(tester.getRect(find.byType(InkWell).last), const Rect.fromLTWH(244, 118, 64, 48));
  });

  testWidgets('maintenance shows a title and can decline without authorizing cleanup', (tester) async {
    const channel = MethodChannel('funread/maintenance');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'labels': {'title': '清理缓存', 'ok': '确定', 'cancel': '否'}, 'message': '确定删除？',
          'background': 0xffffffff, 'text': 0xff000000, 'accent': 0xff334455};
      }
      if (call.method != 'height') actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ConfirmationPanel('maintenance')));
    await tester.pumpAndSettle();
    expect(find.text('清理缓存'), findsOneWidget);
    expect(find.text('确定删除？'), findsOneWidget);
    await tester.tap(find.text('否'));
    await tester.tap(find.text('确定'));
    expect(actions, ['cancel']);
  });

  for (final action in ['cancel', 'ok']) {
    testWidgets('show complete URL and send $action exactly once', (tester) async {
      const channel = MethodChannel('funread/openUrl');
      const labels = {'cancel': '取消', 'ok': '确定'};
      final actions = <String>[];
      final message = '来源😀 正在请求跳转链接/应用，是否跳转？\n\nhttps://ci.invalid/?q=雪&x=+${'x' * 4000}#end';
      var height = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'labels': labels, 'message': message, 'background': 0xffffffff,
            'text': 0xff000000, 'accent': 0xff334455};
        }
        if (call.method == 'height') {
          height = call.arguments;
        } else {
          actions.add(call.method);
        }
        return null;
      });
      await tester.pumpWidget(const MaterialApp(home: ConfirmationPanel('openUrl')));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(height, greaterThan(600));
      expect(tester.widget<Text>(find.text(message)).style?.height, 22 / 16);
      expect(tester.getSize(find.text(labels[action]!)).height, 19);
      final button = find.text(labels[action]!);
      final before = tester.getCenter(button);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(button), before);
      expect(actions, isEmpty);
      await tester.tap(button);
      await tester.tap(button);
      await tester.tap(find.text(labels[action == 'ok' ? 'cancel' : 'ok']!));
      expect(actions, [action]);
    });
  }
}
