import 'dart:convert';
import 'package:funread_app_flutter/reader_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/book_info.dart';

void main() {
  for (final landscape in [false, true]) {
    testWidgets('book info, shelf and chapter actions in landscape=$landscape', (tester) async {
      const channel = MethodChannel('funread/info');
      const book = {
        'name': '雪国', 'by': '作者 林', 'author': '林', 'from': '本地',
        'latest': '终章', 'group': '经典', 'kind': '小说', 'kinds': ['小说', '3KB'],
        'toc': '第一章', 'intro': '简介', 'shelf': false, 'webFile': false,
      };
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'artwork') return {'image': pixel, 'drawName': true, 'drawAuthor': true};
        if (call.method == 'preview') return null;
        if (call.method == 'config') {
          return {
            'ink': landscape, 'backgroundLabel': '背景图', 'landscape': landscape, 'icons': {}, 'edit': 1, 'share': 2,
            'labels': {'title': '书籍详情', 'edit': '编辑', 'share': '分享', 'overflow': '更多',
              'cover': '封面', 'read': '阅读', 'add': '加入书架', 'remove': '移出书架',
              'group': '分组', 'source': '换源', 'toc': '目录'},
            'background': 0xffffffff, 'bottom': 0xffffffff, 'text': 0xff333333,
            'secondary': 0xff666666, 'summary': 0xff666666, 'accent': 0xff006622,
          };
        }
        if (call.method == 'ready') return book;
        if (call.method == 'menu') {
          return [
            {'id': 1, 'title': '编辑'}, {'id': 2, 'title': '分享'},
            {'id': 3, 'title': '允许更新', 'checkable': true, 'checked': true},
          ];
        }
        calls.add(call.method == 'item' ? 'item-${call.arguments}' : call.method);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(const MaterialApp(home: BookInfoScreen()));
      // The loading spinner animates until the engine finishes decoding the default cover.
      await tester.pump();
      for (var i = 0; i < 100 && find.byType(ReaderCover).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.byType(ReaderCover), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(ImageFiltered), landscape ? findsNothing : findsOneWidget);
      expect(find.bySemanticsLabel('背景图'), landscape ? findsNothing : findsOneWidget);
      expect(tester.getSize(find.byType(ReaderCover)),
        landscape ? const Size(130, 182) : const Size(110, 154));
      expect(find.byTooltip('编辑'), findsNothing);
      expect(find.byTooltip('分享'), findsOneWidget);
      expect(find.text('3KB'), findsOneWidget);
      expect(find.text('第一章'), findsOneWidget);
      for (final text in ['雪国', '作者 林', '换源', '分组', '目录', '加入书架']) {
        await tester.tap(find.text(text));
      }
      expect(calls, ['name', 'author', 'source', 'group', 'toc', 'shelf']);
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('update', {
          ...book, 'shelf': true, 'webFile': true,
        })), null);
      await tester.pumpAndSettle();
      expect(find.text('移出书架'), findsOneWidget);
      expect(find.text('目录'), landscape ? findsOneWidget : findsNothing);
      await tester.tap(find.byTooltip('编辑'));
      expect(calls.last, 'item-1');
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsNothing);
      await tester.tap(find.byType(CheckedPopupMenuItem<int>));
      await tester.pumpAndSettle();
      expect(calls.last, 'item-3');
      await tester.tap(find.text('阅读'));
      expect(calls.last, 'read');
    });
  }
}
