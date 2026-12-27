import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/articles.dart';

import 'store.dart';

void main() {
  const channel = MethodChannel('funread/articles/1/0');
  Map<String,Object> articleRows({String origin = 'feed', String title = 'First', bool more = false}) {
    final store = testStore('rssArticles', [
      [origin, '', title, 2, 'a', 'Monday', null, null, null, 'default', false, null],
      if (more) [origin, '', 'Second', 1, 'b', null, null, null, null, 'default', false, null],
    ], related: {
      if (more) 'rssReadRecords': [['a', title, 1234, true]],
    });
    return {'store': store, 'origin': origin, 'sort': ''};
  }
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');

  Map config(int style) => {
    'labels': {'end': 'End', 'error': 'Error', 'retry': 'Again'}, 'failed': 'Details',
    'style': style, 'text': 0xff111111, 'read': 0xff555555, 'secondary': 0xff666666,
    'accent': 0xff224433, 'background': 0xffffffff, 'primary': 0xff224433,
    'placeholder': pixel, 'divider': 0xffeeeeee,
  };

  testWidgets('failed RSS page can retry and open the same link under a new origin', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') return config(0);
      if (call.method == 'ready') return {...articleRows(), 'loading': false, 'more': true};
      calls.add(call);
      if (calls.length == 1) throw PlatformException(code: 'offline', message: 'No connection');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ArticlesScreen(channel: channel)));
    await waitForRows(tester, 'First', 1);
    expect(calls.single.method, 'more');
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('No connection'), findsOneWidget);
    await tester.tap(find.text('Again'));
    await tester.pump();
    expect(calls.last.arguments, true);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      MethodCall('rows', articleRows(origin: 'other', title: 'Other title'))), null);
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('state', {'loading': false, 'more': false})), null);
    await waitForRows(tester, 'Other title', 1);
    expect(find.text('Details'), findsNothing);
    await tester.tap(find.text('Other title'));
    expect(calls.last.method, 'read');
    expect(calls.last.arguments, {'origin': 'other', 'link': 'a', 'title': 'Other title'});
  });

  testWidgets('categories use independent lists and restore the selected tab after a layout change', (tester) async {
    const sort = MethodChannel('funread/rssSort');
    final messenger = tester.binding.defaultBinaryMessenger;
    final selections = <int>[];
    Map state(int revision, int index) => {
      'tabs': ['Recent', 'Other', 'More'], 'revision': revision, 'index': index, 'title': 'Feed',
    };
    Future<void> select(int revision, int index) => messenger.handlePlatformMessage(
      sort.name, sort.codec.encodeMethodCall(MethodCall('update', state(revision, index))), null,
    );
    messenger.setMockMethodCallHandler(sort, (call) async {
      if (call.method == 'config') {
        return {...config(0), 'labels': {'more': 'Actions'}, 'state': state(1, 0)};
      }
      expect(call.method, 'tab');
      final index = call.arguments['index'] as int;
      selections.add(index);
      await select(call.arguments['revision'], index);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(sort, null));
    for (final revision in [1, 2]) {
      for (var i = 0; i < 3; i++) {
        final articles = MethodChannel('funread/articles/$revision/$i');
        messenger.setMockMethodCallHandler(articles, (call) async {
          if (call.method == 'config') return config(revision - 1);
          expect(call.method, 'ready');
          return {...articleRows(title: 'Article $revision-$i'), 'loading': false, 'more': false};
        });
        addTearDown(() => messenger.setMockMethodCallHandler(articles, null));
      }
    }
    await tester.pumpWidget(const MaterialApp(home: RssScreen()));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Article 1-0', 1);
    await tester.drag(find.byType(TabBarView), const Offset(-550, 0));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Article 1-1', 1);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Article 1-2', 1);
    await select(2, 2);
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Article 2-2', 1);
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    await waitForRows(tester, 'Article 2-0', 1);
    expect(selections, [1, 2, 0]);
    await tester.pumpWidget(const SizedBox());
  });

  for (final style in [0, 1, 2]) {
    testWidgets('RSS layout $style loads the next page, opens and marks read', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') return config(style);
        if (call.method == 'ready') {
          return {...articleRows(), 'loading': false, 'more': true};
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> event(String method, Object data) async {
        await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, data)), null);
        await tester.pump();
      }

      await tester.pumpWidget(const MaterialApp(home: ArticlesScreen(channel: channel)));
      for (var i = 0; i < 100 && calls.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(calls.single.method, 'more');
      expect(calls.single.arguments, false);
      await event('rows', articleRows(more: true));
      await event('state', {'loading': false, 'more': false});
      await waitForRows(tester, 'Second', 1);
      final first = find.text('First');
      final second = find.text('Second');
      expect(tester.widget<Text>(first).style!.color, const Color(0xff555555));
      expect(tester.getTopLeft(first).dy == tester.getTopLeft(second).dy, style == 2);
      await tester.tap(second);
      expect(calls.last.method, 'read');
      expect(calls.last.arguments, {'origin': 'feed', 'link': 'b', 'title': 'Second'});
      await tester.tap(find.text('End'));
      expect(calls.last.arguments, true);
      await event('state', {'loading': false, 'more': false, 'error': 'Offline'});
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      await tester.tap(find.text('Again'));
      await tester.pump();
      expect(calls.where((c) => c.method == 'more'), hasLength(3));
    });
  }
}
