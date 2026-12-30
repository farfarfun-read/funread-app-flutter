import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/document.dart';
import 'package:funread_app_flutter/file_manager.dart';
import 'package:funread_app_flutter/source_debug.dart';
import 'package:funread_app_flutter/source_fields.dart';
import 'package:funread_app_flutter/source_guide.dart';
import 'package:funread_app_flutter/url_option.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};

class _Storage extends PathProviderPlatform {
  _Storage(this.directory);
  final Directory directory;
  @override
  Future<String?> getExternalStoragePath() async => directory.path;
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _wait(WidgetTester tester, Finder target, {bool absent = false}) async {
  for (var i = 0; i < 100 && target.evaluate().isEmpty != absent; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, absent ? findsNothing : findsWidgets);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('书源键盘按焦点切换分组和文件，URL 参数替换原 UTF-16 反向选区，取消不改动', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    Map? result;
    await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
      original: const {'bookSourceName': '示例', 'bookSourceUrl': 'https://book.invalid', 'bookSourceGroup': '甲,😀,乙'},
      rss: false, groups: () async => ['科幻', '历史'], pickFile: () async => null, help: (_) async {},
      save: (draft) async { result = draft; },
    )));
    final group = find.byKey(const ValueKey((0, 'bookSourceGroup')));
    await tester.tap(group);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(group);
    input.controller!.selection = const TextSelection(baseOffset: 4, extentOffset: 2);
    await _tap(tester, '❓');
    expect(find.text('选择文件'), findsNothing);
    expect(find.text('书源教程'), findsOneWidget);
    await _tap(tester, '插入分组');
    await _tap(tester, '科幻');
    expect(input.controller!.text, '甲,科幻,乙');
    expect(input.controller!.selection.baseOffset, 4);
    expect(input.focusNode!.hasFocus, isTrue);

    await _tap(tester, '搜索');
    final search = find.byKey(const ValueKey((1, 'searchUrl')));
    await tester.enterText(search, 'a😀b');
    final controller = tester.widget<TextField>(search).controller!;
    controller.selection = const TextSelection(baseOffset: 3, extentOffset: 1);
    await _tap(tester, '❓');
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('插入分组'), findsNothing);
    await _tap(tester, '插入URL参数');
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(controller.text, 'a😀b');
    await _tap(tester, '❓');
    await _tap(tester, '插入URL参数');
    final fields = find.descendant(of: find.byType(UrlOptionPanel), matching: find.byType(TextField));
    const body = 'q="雪😀"&type=1';
    await tester.ensureVisible(fields.at(3));
    await tester.enterText(fields.at(3), body);
    await _tap(tester, '确定');
    final expected = 'a${urlOptionText({'body': body})}b';
    expect(controller.text, expected);
    expect(controller.selection.baseOffset, expected.length - 1);
    expect(result, isNull);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(result!['bookSourceGroup'], '甲,科幻,乙');
    expect(result!['searchUrl'], expected);
  });

  testWidgets('订阅源键盘和更多菜单显示原版随包帮助，文件选择只插入 URI 或自带选择器路径', (tester) async {
    final previous = PathProviderPlatform.instance;
    final storage = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('source-help-');
      await File('${root.path}/无扩展名').writeAsString('不应被读取');
      return root;
    }))!;
    PathProviderPlatform.instance = _Storage(storage);
    addTearDown(() {
      PathProviderPlatform.instance = previous;
      return storage.delete(recursive: true);
    });
    const uri = 'content://example.invalid/document/primary%3ADownload%2Fbook%20%231.js';
    const channel = MethodChannel('flutter_file_dialog');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFile');
      expect(call.arguments['copyFileToCacheDir'], isFalse);
      return uri;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    final guides = {
      for (final guide in SourceGuide.values)
        guide: File('android/app/src/main/assets/web/help/md/${guide.name}.md').readAsStringSync(),
    };
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => SourceFieldsPanel(
      original: const {'sourceName': '示例', 'sourceUrl': 'https://rss.invalid'},
      rss: true, showInitialHelp: true, pickFile: () => pickFileReference(context, _colors),
      help: (guide) async {
        final content = await guide.load();
        if (context.mounted) await showSourceText(context, _colors, (_) {}, '帮助', content, markdown: true);
      },
      save: (_) async => fail('帮助和插入不能自动保存'),
    ))));
    Future<void> checkGuide(SourceGuide guide) async {
      final heading = guides[guide]!.split('\n').first.substring(2).trim();
      await _wait(tester, find.textContaining(heading, findRichText: true));
      final document = tester.widget<ReaderDocument>(find.byType(ReaderDocument));
      expect(document.markdown, isTrue);
      expect(document.content, guides[guide]);
      expect(document.color, const Color(0xa6000000));
      expect(tester.widget<Dialog>(find.byType(Dialog).last).elevation, 20);
      expect(tester.getSize(find.widgetWithText(TextButton, '关闭')).width, 52);
      await _tap(tester, '关闭');
    }
    await checkGuide(SourceGuide.ruleHelp);
    final group = find.byKey(const ValueKey((0, 'sourceGroup')));
    await tester.tap(group);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(group).controller!;
    await _tap(tester, '❓');
    expect(find.text('订阅源教程'), findsOneWidget);
    expect(find.text('插入分组'), findsNothing);
    await _tap(tester, '选择文件');
    await _tap(tester, '系统文件选择器');
    expect(input.text, uri);
    input.selection = TextSelection(baseOffset: 0, extentOffset: uri.length);
    await _tap(tester, '❓');
    await _tap(tester, '选择文件');
    await _tap(tester, '自带文件选择器');
    await _wait(tester, find.text('无扩展名'));
    await _tap(tester, '无扩展名');
    await tester.tap(find.text('确定'));
    await _wait(tester, find.byType(FileManagerScreen), absent: true);
    expect(input.text, '${storage.path}/无扩展名');
    for (final (action, guide) in [('帮助', SourceGuide.ruleHelp), ('js教程', SourceGuide.jsHelp), ('正则教程', SourceGuide.regexHelp)]) {
      if (action == '帮助') {
        await tester.tap(find.byTooltip('更多菜单'));
        await tester.pumpAndSettle();
      } else {
        await _tap(tester, '❓');
      }
      await tester.ensureVisible(find.text(action));
      await tester.tap(find.text(action));
      await checkGuide(guide);
    }
    expect(input.text, '${storage.path}/无扩展名');
  });
}
