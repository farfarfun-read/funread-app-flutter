import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/fonts.dart';
import 'package:funread_app_flutter/font_files.dart';
import 'package:funread_app_flutter/reading_settings.dart';

void main() {
  test('自选字体按主题隔离，读取旧版单文件，损坏的替换不覆盖已有字体', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final style = readingSettings({
      'font': 3, 'fontSlot': 0, 'systemFont': 2,
      'sharedLayout': {'font': 3, 'fontSlot': 1},
      'styles': [{...defaultPapers.first, 'layout': {'font': 3}}],
    });
    expect(systemTypeface(style), 2);
    expect(freeFontSlot(style), 2);
    expect(customFontLayouts(style).map(fontKey), ['reader-font-0', 'reader-font-1', 'reader-font']);
    expect(() => fontKey({'fontSlot': '../book'}), throwsFormatException);
    expect(() => fontKey({'fontSlot': 203}), throwsFormatException);
    final original = Uint8List(12)..[1] = 1;
    await saveReaderFont(dir.path, style, XFile.fromData(original), family: '甲');
    await saveReaderFont(dir.path, style['sharedLayout'], XFile.fromData(original), family: '乙');
    await expectLater(saveReaderFont(dir.path, style, XFile.fromData(Uint8List(3))), throwsFormatException);
    expect(await readingFont(dir.path, style), '甲');
    expect(await readingFont(dir.path, style['sharedLayout']), '乙');
    expect(await File('${dir.path}/reader-font-0').readAsBytes(), original);
    expect(await readingFont(dir.path, {'font': 1}), 'serif');
    expect(await readingFont(dir.path, {'systemFont': 2}), 'monospace');
  });

  test('字体目录只列出字体，合并应用文件时优先用户目录，拒绝路径替换', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final local = await Directory('${dir.path}/font').create();
    final font = await File('${dir.path}/乙.TTF').writeAsBytes([1]);
    await File('${local.path}/乙.TTF').create();
    await File('${local.path}/甲.otf').create();
    await File('${dir.path}/说明.txt').create();
    await Link('${dir.path}/链接.ttf').create(font.path);
    final files = await fontFiles(dir.uri, local);
    expect(files.keys, ['甲.otf', '乙.TTF']);
    expect(files['乙.TTF'], font.uri);
    final chosen = await fontFile('乙.TTF', font.uri);
    expect(chosen.name, '乙.TTF');
    expect(() => checkFont(Uint8List.fromList([1])), throwsFormatException);
    await expectLater(fontFile('链接.ttf', Uri.file('${dir.path}/链接.ttf')), throwsA(isA<FileSystemException>()));
    await expectLater(fontFile('a.ttf', Uri.parse('https://example.org/a.ttf')), throwsFormatException);
    expect(readingSettings({'font': 3, 'fontName': '乙.TTF'})['fontName'], '乙.TTF');
    expect(readingSettings({'font': 3, 'fontName': '../乙.TTF'}), isNot(contains('fontName')));
    expect(readingSettings({'font': 0, 'fontName': '乙.TTF'}), isNot(contains('fontName')));
  });

  testWidgets('font rows use the latest directory and preserve system family indices', (tester) async {
    const channel = MethodChannel('funread/fonts');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'title': '字体', 'default': '默认字体', 'system': '系统字体', 'folder': '切换目录'},
          'primary': 0xff111111, 'text': 0xff222222, 'accent': 0xff006600,
          'background': 0xffffffff, 'secondary': 0xff555555, 'divider': 0xffaaaaaa,
          'revision': 3, 'names': ['雪.ttf'], 'current': '雪.ttf',
          'families': ['默认', '衬线', '等宽'],
          'check': base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
        };
      }
      if (call.method == 'pickOption') {
        expect(call.arguments['title'], '系统字体');
        expect(call.arguments['items'][2], '等宽');
        return 2;
      }
      if (call.method != 'preview') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: FontsPanel()));
    await tester.pumpAndSettle();
    expect(find.byType(ImageIcon), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('切换目录'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'folder');
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('rows', {
        'revision': 4, 'names': ['雨.otf'], 'current': '雪.ttf',
      })), (_) {});
    await tester.pumpAndSettle();
    expect(find.byType(ImageIcon), findsNothing);
    await tester.tap(find.text('雨.otf'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'select');
    expect(calls.last.arguments, {'revision': 4, 'index': 0});
    await tester.tap(find.text('默认字体'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'system');
    expect(calls.last.arguments, 2);
  });
}
