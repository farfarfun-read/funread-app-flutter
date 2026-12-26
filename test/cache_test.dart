import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/cache.dart';

void main() {
  testWidgets('cache actions target a URL and export messages replace progress', (tester) async {
    const channel = MethodChannel('funread/cache');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final calls = <MethodCall>[];
    final web = {'url': 'web', 'name': '雪', 'author': 'A', 'status': 'Loading', 'total': 8,
      'running': false, 'local': false};
    final local = {...web, 'url': 'local', 'local': true, 'status': 'Local'};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff444444,
          'text': 0xff111111, 'secondary': 0xff555555, 'groupIcon': pixel, 'start': pixel, 'stop': pixel,
          'labels': {'start': 'Start', 'stop': 'Stop', 'export': 'Export',
            'download': 'Download', 'after': 'Remaining', 'all': 'Everything',
            'group': 'Group', 'more': 'Options', 'title': 'Offline'},
        };
      }
      if (call.method == 'ready') return {'subtitle': 'Default', 'running': false, 'rows': [web, local]};
      if (call.method == 'groups') return [{'id': 1 << 53, 'title': 'Fiction'}];
      if (call.method == 'menu') {
        return [{'id': 17, 'title': 'Purify', 'checkable': true, 'checked': true}];
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> send(String method, Object data) async {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall(method, data)), null);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const MaterialApp(home: CacheScreen()));
    await tester.pumpAndSettle();
    expect(find.text('雪'), findsNWidgets(2));
    expect(find.byType(ImageIcon), findsNWidgets(3));
    expect(find.text('Default'), findsOneWidget);
    await tester.longPress(find.byTooltip('Download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Everything'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'download');
    expect(calls.single.arguments, true);
    await tester.tap(find.byTooltip('Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fiction'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'group');
    expect(calls.last.arguments, 1 << 53);
    await send('header', {'subtitle': 'Fiction', 'running': true});
    expect(find.text('Fiction'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop'));
    expect(calls.last.method, 'download');
    expect(calls.last.arguments, false);
    await send('header', {'subtitle': 'Fiction', 'running': false});
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, 'Purify'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'action');
    expect(calls.last.arguments, 17);
    calls.clear();
    await tester.tap(find.byTooltip('Start'));
    expect(calls.single.method, 'toggle');
    expect(calls.single.arguments, 'web');
    final downloading = {...web, 'status': '3/8', 'running': true, 'progress': 3};
    await send('row', downloading);
    expect(find.text('3/8'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 3 / 8);
    await tester.tap(find.byTooltip('Stop'));
    expect(calls.last.method, 'toggle');
    await send('row', {...downloading, 'message': 'Export failed'});
    expect(find.text('Export failed'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await send('rows', [local]);
    await send('row', downloading);
    expect(find.text('3/8'), findsNothing);
    await tester.tap(find.text('Export'));
    expect(calls.last.method, 'export');
    expect(calls.last.arguments, 'local');
  });
}
