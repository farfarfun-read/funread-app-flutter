import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/wait.dart';

void main() {
  testWidgets('opening a file shows the compact spinner and a loading label', (tester) async {
    const channel = MethodChannel('funread/fileLoading');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => {
      'labels': {'loading': '加载中'}, 'accent': 0xff224466,
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: FileLoading())));
    await tester.pump();
    expect(find.bySemanticsLabel('加载中'), findsOneWidget);
    expect(tester.getSize(find.byType(FileLoading)), const Size.square(36));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shelf link keeps its metadata space and handles cancel once', (tester) async {
    const channel = MethodChannel('funread/shelfLink');
    final messenger = tester.binding.defaultBinaryMessenger;
    final heights = <int>[];
    var cancels = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'title': '添加到书架', 'cancel': '取消'}, 'loading': true,
          'background': 0xffffffff, 'accent': 0xff224466, 'text': 0xff202020, 'secondary': 0xff606060,
        };
      }
      if (call.method == 'height') heights.add(call.arguments as int);
      if (call.method == 'cancel') cancels++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: WaitPanel(shelfLink: true)));
    await tester.pump();
    expect(find.text('添加到书架'), findsOneWidget);
    final arcs = find.byWidgetPredicate((w) => w is CustomPaint && w.size == const Size.square(48));
    expect(arcs, findsOneWidget);
    expect(tester.getCenter(arcs).dy, 88);
    expect(tester.getTopLeft(find.text('取消')).dy, 134);
    await tester.pump(const Duration(milliseconds: 32));
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('loading', false)), null);
    await tester.pumpAndSettle();
    expect(arcs, findsNothing);
    expect(heights.single, 169);
    await tester.tap(find.text('取消'));
    await tester.tap(find.text('取消'));
    expect(cancels, 1);
  });

  testWidgets('progress message wraps and the dialog shrinks when the count changes', (tester) async {
    const channel = MethodChannel('funread/wait');
    final messenger = tester.binding.defaultBinaryMessenger;
    final heights = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'message': '加载中', 'background': 0xff202020, 'text': 0xffffffff, 'accent': 0xff224466};
      }
      if (call.method == 'height') heights.add(call.arguments as int);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(width: 220, height: 70, child: WaitPanel()))));
    await tester.pump();
    expect(find.text('加载中'), findsOneWidget);
    final spinner = find.byType(CircularProgressIndicator);
    expect(tester.getSize(spinner), const Size.square(20));
    expect(tester.widget<CircularProgressIndicator>(spinner).color, const Color(0xff224466));
    final initial = heights.single;
    expect(initial, 74);
    for (final message in ['添加中... (1)\n长书名 雪😀\n正在更新目录', '2']) {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('message', message)), null);
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      expect(find.text('加载中'), findsNothing);
    }
    expect(heights[1], greaterThan(initial));
    expect(heights.last, initial);
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: true), child: WaitPanel())));
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(tester.getSize(find.byIcon(Icons.refresh)), const Size.square(30));
    expect(heights.last, initial);
  });
}
