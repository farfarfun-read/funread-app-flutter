import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/direct_link.dart';
import 'package:funread_app_flutter/library_reader.dart';
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/reader_theme.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:funread_app_flutter/share_json.dart';
import 'package:funread_app_flutter/speech_picker.dart';

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};
const _first = {
  'id': -10, 'name': 'A 语音', 'url': 'https://example.invalid/tts?q={{speakText}}',
  'contentType': 'audio/mpeg', 'concurrentRate': '0', 'enabledCookieJar': true, 'lastUpdateTime': 125,
  'header': '{"Authorization":"private-key","Cookie":"private-session","User-Agent":"mobile"}',
};
const _second = {
  'id': 15, 'name': 'B 语音', 'url': 'https://example.invalid/voice',
  'enabledCookieJar': false, 'lastUpdateTime': 89, 'loginUi': '[{"name":"Account","type":"text"}]',
};

Future<void> _wait(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 120 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, findsOneWidget);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('朗读引擎的导出仅保留原版实体字段，公开副本另外去除私有请求头', () {
    final engine = speechEngineRecord({
      ..._first, 'enabledCookieJar': 1, 'loginUrl': null, 'loginInfo': 'hidden',
      '#cookie': 'hidden', #session: 'hidden', 'variable': 'hidden',
    });
    expect(engine, _first);
    final original = utf8.encode(jsonEncode([engine, {..._second, 'header': '<js>private-key</js>'}]));
    final safe = publicSourceJson(original, speech: true);
    expect(jsonDecode(utf8.decode(safe)), [
      {..._first, 'header': '{"User-Agent":"mobile"}'}, _second,
    ]);
    expect(utf8.decode(original), contains('private-key'));
    expect(() => publicSourceJson(original), throwsFormatException);
    expect(() => publicSourceJson(utf8.encode('[{"bookSourceUrl":"https://example.invalid"}]'), speech: true),
        throwsFormatException);
  });

  testWidgets('朗读引擎先临时选择，按书或全局保存并刷新摘要，导入和删除按版本重新读取', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const tts = MethodChannel('flutter_tts');
    const package = 'org.example.androidthread';
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(tts, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getVoices' => throw PlatformException(code: 'unsupported'),
        'getEngines' => [package],
        'getDefaultEngine' => 'org.example.default',
        _ => 1,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('speech-picker-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final url = (await tester.runAsync(() async {
      final file = await File('${root.path}/books/tts/book.txt').create(recursive: true);
      await file.writeAsString('第一章\n不应上传的正文。');
      return db.importLocal(file.path, '朗读测试.txt');
    }))!;
    final styles = <Map>[], imports = <String>[];
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: LibraryReader(
      library: db, url: url, recordTime: false, fontSize: 20, style: const {},
      onImportSpeech: (action) async {
        imports.add(action);
        await db.importRules('httpTts', [_first]);
      },
      onStyle: styles.add, onFontSize: (_) {}, dark: false,
    ))));
    Future<String?> bookChoice() async {
      final book = await tester.runAsync(() => db.book(url));
      return jsonDecode(book!['readConfig'] ?? '{}')['ttsEngine'];
    }
    final picker = find.byType(SpeechEnginePicker);
    Finder option(String title) => find.descendant(of: picker, matching: find.text(title));
    Future<void> open() async {
      await _tap(tester, find.text('朗读引擎'));
      await _wait(tester, option('系统默认'));
    }
    await _wait(tester, find.byType(ReadingPages));
    await _tap(tester, find.byType(ReadingPages));
    await tester.longPress(find.byTooltip('朗读'));
    await _wait(tester, find.text('主菜单'));
    await _tap(tester, find.text('设置'));
    await open();
    expect(option('SYS'), findsNWidgets(2));
    await _tap(tester, option(package));
    await _tap(tester, option('取消'));
    await _wait(tester, find.text('系统 TTS'));
    expect(await bookChoice(), isNull);
    expect(styles, isEmpty);
    expect(calls.map((it) => it.method), ['getVoices', 'getEngines']);
    await open();
    await _tap(tester, option(package));
    await _tap(tester, option('书'));
    await _wait(tester, find.text(package));
    expect(jsonDecode((await bookChoice())!)['value'], package);
    expect(styles, isEmpty);
    await open();
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, 'sys:$package');
    await _tap(tester, find.descendant(of: picker, matching: find.byTooltip('更多选项')));
    for (final label in ['导入默认规则', '本地导入', '网络导入', '导出']) {
      expect(find.text(label), findsOneWidget);
    }
    await _tap(tester, find.text('本地导入'));
    await _wait(tester, option('A 语音'));
    expect(imports, ['file']);
    expect(find.descendant(of: picker, matching: find.byTooltip('编辑')), findsOneWidget);
    await _tap(tester, find.descendant(of: picker, matching: find.byTooltip('删除')));
    expect(find.textContaining('A 语音'), findsNWidgets(2));
    await _tap(tester, find.text('是'));
    for (var i = 0; i < 120 && option('A 语音').evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(option('A 语音'), findsNothing);
    expect(await tester.runAsync(db.speechEngines), isEmpty);
    await _tap(tester, option('系统默认'));
    await _tap(tester, option('全局'));
    await _wait(tester, find.text('系统默认'));
    expect(await bookChoice(), isNull);
    expect(jsonDecode(styles.single['ttsEngine']), {'title': '系统默认', 'value': ''});
    expect(calls.where((it) => it.method == 'setEngine').map((it) => it.arguments), [package, 'org.example.default']);
    expect(calls.where((it) => it.method == 'speak'), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final reader in [false, true]) {
    testWidgets('从${reader ? '书内朗读设置' : '在线朗读管理'}导出全部引擎，保留发布版本并排除系统音色', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      const tts = MethodChannel('flutter_tts');
      const files = MethodChannel('flutter_file_dialog');
      const tree = 'content://fixture.invalid/tree/primary%3ADownload';
      final calls = <String>[], writes = <Map>[], copied = <String>[], styles = <Map>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(tts, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'getVoices' => [{'name': '临时音色', 'locale': 'zh_CN'}],
          'getEngines' => ['系统引擎'],
          _ => 1,
        };
      });
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'pickDirectory') return tree;
        expect(call.method, 'saveFileToDirectory');
        writes.add(call.arguments);
        return '/tree/primary:Download/document/primary:Download/httpTts.json';
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add(call.arguments['text']);
        return null;
      });
      addTearDown(() {
        for (final channel in [tts, files, SystemChannels.platform]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('speech-export-')))!;
      addTearDown(() => root.delete(recursive: true));
      final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
      addTearDown(db.close);
      final book = await tester.runAsync(() async {
        await db.importRules('httpTts', [_second, _first]);
        expect((await db.speechEngines()).first['lastUpdateTime'], isNot(125));
        final text = await File('${root.path}/books/input/book.txt').create(recursive: true);
        await text.writeAsString('第一章\n不应上传的正文。');
        return db.importLocal(text.path, '本地阅读.txt');
      });
      await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: reader
          ? LibraryReader(library: db, url: book!, recordTime: false, fontSize: 20, style: const {},
              onStyle: styles.add, onFontSize: (_) {}, dark: false)
          : LibraryRules(library: db, colors: _colors, importRules: (_, _) async {}, help: (_) async {}))));
      if (reader) {
        await _wait(tester, find.byType(ReadingPages));
        await _tap(tester, find.byType(ReadingPages));
        await tester.longPress(find.byTooltip('朗读'));
        await _wait(tester, find.text('主菜单'));
        await _tap(tester, find.text('设置'));
        await _wait(tester, find.text('朗读引擎'));
        await _tap(tester, find.text('朗读引擎'));
        await _wait(tester, find.text('系统引擎'));
        expect(find.textContaining('临时音色'), findsNothing);
        await tester.longPress(find.text('系统默认'));
        await tester.pumpAndSettle();
        expect(find.text('系统音色（仅本次）'), findsOneWidget);
        expect(find.textContaining('临时音色'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.textContaining('临时音色'), findsNothing);
      } else {
        await tester.tap(find.text('在线朗读'));
      }
      await _wait(tester, find.text('A 语音'));
      Future<void> export() async {
        final menu = find.descendant(of: find.byType(AppBar), matching: find.byTooltip('更多选项'));
        await _tap(tester, menu);
        await _tap(tester, find.text('导出'));
        await _wait(tester, find.text('系统文件夹选择器'));
      }

      await export();
      await _tap(tester, find.text('系统文件夹选择器'));
      await _wait(tester, find.text('导出成功'));
      expect(writes.single['fileName'], 'httpTts.json');
      expect(writes.single['mimeType'], 'application/json');
      expect(writes.single['replace'], false);
      final data = utf8.decode(writes.single['data']);
      expect(data, startsWith('[\n  {'));
      expect(jsonDecode(data), [_first, _second]);
      expect(copied, isEmpty);
      await _tap(tester, find.text('确认'));
      expect(copied, ['$tree/document/primary%3ADownload%2FhttpTts.json']);

      if (!reader) {
        await DirectLinkRule.fromJson({
          'uploadUrl': 'https://example.invalid/share,{"body":{"file":"fileRequest"}}',
          'downloadUrlRule': r'$.url', 'summary': '测试上传',
        }).save();
        await export();
        await _tap(tester, find.text('上传 URL'));
        await _wait(tester, find.text('确认上传'));
        expect(find.text('httpTts.json'), findsOneWidget);
        await _tap(tester, find.text('查看上传内容'));
        expect(find.textContaining('private-'), findsNothing);
        expect(find.textContaining('mobile'), findsOneWidget);
        await _tap(tester, find.text('确认'));
        await _tap(tester, find.text('取消'));
        expect(writes, hasLength(1));
        expect(copied, hasLength(1));
      }
      expect(calls, reader ? ['getVoices', 'getEngines'] : isEmpty);
      if (reader) {
        await tester.longPress(find.text('系统默认'));
        await tester.pumpAndSettle();
        await _tap(tester, find.textContaining('临时音色'));
        expect(calls, ['getVoices', 'getEngines', 'setVoice']);
        expect(find.byType(SpeechEnginePicker), findsNothing);
        final saved = await tester.runAsync(() => db.book(book!));
        expect(jsonDecode(saved!['readConfig'] ?? '{}')['ttsEngine'], isNull);
      }
      expect(styles.where((style) => style['ttsEngine'] != null), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
