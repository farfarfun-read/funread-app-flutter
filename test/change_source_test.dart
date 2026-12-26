import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/change_source.dart';

void main() {
  for (final chapter in [false, true]) {
    testWidgets('source selection, voting and menu by URL (chapter=$chapter)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const channel = MethodChannel('funread/changeSource');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'background': 0xffffffff, 'text': 0xff000000, 'secondary': 0xff888888,
            'title': 'Title', 'author': 'Writer', 'screen': pixel, 'refresh': pixel, 'stop': pixel,
            'primary': 0xff111111, 'chapter': chapter, 'praise': pixel, 'check': pixel,
            'red': 0xffff0000, 'lightRed': 0xffffcccc, 'blue': 0xff0000ff, 'lightBlue': 0xffccccff,
            'labels': {for (final key in ['like', 'dislike', 'top', 'bottom', 'edit', 'disable', 'delete',
              'screen', 'refresh', 'stop', 'up', 'down', 'more', 'manage', 'refreshList', 'checkAuthor',
              'loadWords', 'loadInfo', 'loadToc', 'group', 'all', 'close', 'hide']) key: key},
          };
        }
        if (call.method == 'ready') {
          return [
            for (final i in [0, 1]) {
              'name': 'Source $i', 'url': 'book$i', 'source': 'origin$i', 'author': '雪',
              'last': '章😀', 'score': 0, 'current': i == 0, 'words': i == 0 ? '300 字' : '', 'time': '',
            },
          ];
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: ChangeSourceResults()));
      await tester.pumpAndSettle();
      expect(find.text('Writer'), chapter ? findsNothing : findsOneWidget);
      expect(tester.widget<Text>(find.text('Title')).style!.color, Colors.white);
      expect(find.text('300 字'), findsOneWidget);
      await tester.tap(find.text('Source 0'));
      await tester.pump();
      expect(calls.length, chapter ? 1 : 0);
      if (chapter) expect(calls.single.arguments['url'], 'book0');
      await tester.tap(find.text('Source 1'));
      expect(calls.last.method, 'select');
      expect(calls.last.arguments, {'url': 'book1', 'source': 'origin1'});
      // Two accessibility activations may arrive before the next frame.
      final like = find.bySemanticsLabel('like').first;
      await tester.tap(like);
      await tester.tap(like);
      expect(calls.reversed.take(2).map((call) => call.arguments['score']), [0, 1]);
      await tester.pumpAndSettle();
      for (final score in [1, 0, -1]) {
        await tester.tap(find.bySemanticsLabel(score < 0 ? 'dislike' : 'like').first);
        await tester.pumpAndSettle();
        expect(calls.last.method, 'score');
        expect(calls.last.arguments, {'url': 'book0', 'source': 'origin0', 'score': score});
      }
      await tester.longPress(find.text('Source 1'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'pickerOpened');
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('dismissPicker')), null);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'pickerClosed');
      expect(find.text('delete'), findsNothing);
      expect(find.text('Source 1'), findsOneWidget);
      await tester.longPress(find.text('Source 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'delete');
      expect(calls.last.arguments, {'url': 'book1', 'source': 'origin1'});
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
        const MethodCall('panel', {'groups': ['fiction'], 'progress': '2 / 4', 'loadWords': true})), null);
      await tester.pumpAndSettle();
      expect(find.text('2 / 4'), findsOneWidget);
      await tester.tap(find.byTooltip('more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('group'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'fiction'));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'key': 'group', 'value': 'fiction'});
      await tester.tap(find.byTooltip('screen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'new');
      expect(calls.last.arguments, {'key': 'screen', 'value': 'new'});
      await tester.tap(find.byTooltip('close'));
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'key': 'screen', 'value': ''});
      if (chapter) {
        const chapters = MethodChannel('funread/chapters');
        messenger.setMockMethodCallHandler(chapters, (call) async {
          if (call.method == 'config') {
            return {'picker': true, 'background': 0xffffffff, 'volume': 0xffcccccc,
              'accent': 0xff006622, 'text': 0xff333333, 'secondary': 0xff666666,
              'labels': {'success': 'selected'}};
          }
          if (call.method == 'ready') {
            return {'current': 0, 'start': 0, 'generation': 2, 'label': '', 'meta': [0], 'words': false};
          }
          return [[0, 'CI First', null, null, false, false, true]];
        });
        addTearDown(() => messenger.setMockMethodCallHandler(chapters, null));
        await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
          const MethodCall('panel', {'toc': {'visible': true, 'generation': 2}})), null);
        await tester.pumpAndSettle();
        expect(find.text('CI First'), findsOneWidget);
        await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(const MethodCall('dismissPicker')), null);
        await tester.pumpAndSettle();
        expect(calls.last.method, 'hideChapters');
      }
    });
  }
}
