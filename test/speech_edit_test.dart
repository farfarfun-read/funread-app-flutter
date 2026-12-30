import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/reader_theme.dart';
import 'package:funread_app_flutter/source_fields.dart';

const _colors = {
  'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8,
  'background': 0xfff6f7fb, 'secondary': 0xff737373,
};
const _engine = {
  'id': -29,
  'name': '原引擎',
  'url': 'https://example.invalid/tts',
  'enabledCookieJar': true,
  'lastUpdateTime': 98,
  'concurrentRate': '250',
  'loginUrl': 'function login(){}',
  'loginUi': [{'name': 'id', 'type': 'text'}],
  'loginCheckJs': 'var a = result;',
  'jsLib': 'var old = true;',
};

void main() {
  test('粘贴朗读对象和数组时只读首条的配置字段，忽略编号、版本和登录数据', () {
    for (final input in [_engine, [_engine, 123]]) {
      final parsed = pastedSpeechEngine(jsonEncode(input));
      expect(parsed['name'], '原引擎');
      expect(parsed['loginUi'], jsonEncode(_engine['loginUi']));
      expect(parsed.containsKey('id'), isFalse);
      expect(parsed.containsKey('lastUpdateTime'), isFalse);
    }
    expect(pastedSpeechEngine(jsonEncode({..._engine, 'loginInfo': 'secret', '#session': true})),
        pastedSpeechEngine(jsonEncode(_engine)));
    for (final invalid in ['invalid', '[]', '{"url":"https://example.invalid"}']) {
      expect(() => pastedSpeechEngine(invalid), throwsFormatException);
    }
  });

  testWidgets('朗读编辑器读写完整配置，保存后旧版本不可覆盖，同一记录保留编号', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('speech-edit-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final original = (await tester.runAsync(() async {
      await db.importRules('httpTts', [_engine]);
      return (await db.speechEngines()).single;
    }))!;
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: Builder(
      builder: (context) => TextButton(
        onPressed: () => editSpeechEngine(context, db, original, _colors), child: const Text('编辑')),
    ))));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('朗读引擎'), findsOneWidget);
    final page = find.byType(SourceFieldsPanel);
    Finder field(String key) => find.byKey(ValueKey((0, key)));
    String text(String key) => tester.widget<TextField>(field(key)).controller!.text;
    expect(text('concurrentRate'), '250');
    expect(jsonDecode(text('loginUi')), _engine['loginUi']);
    expect(text('loginCheckJs'), _engine['loginCheckJs']);
    final platform = tester.binding.defaultBinaryMessenger;
    platform.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': jsonEncode([{
          ..._engine, 'id': 77, 'lastUpdateTime': 888, 'name': '新引擎',
          'loginUi': [{'name': 'password', 'type': 'password'}],
          'loginCheckJs': 'var response = result; response',
          'loginUrl': 'https://example.invalid/login',
          'concurrentRate': '500', 'header': {'Accept': 'audio/wav'},
        }])};
      }
      return null;
    });
    addTearDown(() => platform.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('粘贴源'));
    await tester.pumpAndSettle();
    expect(text('name'), '新引擎');
    expect(text('concurrentRate'), '500');
    await tester.enterText(field('loginCheckJs'), 'var check = result; check');
    await tester.tap(find.byTooltip('保存'));
    for (var i = 0; i < 100 && page.evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(page, findsNothing);
    final saved = (await tester.runAsync(db.speechEngines))!.single;
    expect(saved['id'], -29);
    expect(saved['lastUpdateTime'], greaterThan(original['lastUpdateTime']));
    expect(saved['name'], '新引擎');
    expect(saved['concurrentRate'], '500');
    expect(jsonDecode(saved['loginUi']).single['type'], 'password');
    expect(saved['loginUrl'], 'https://example.invalid/login');
    expect(saved['loginCheckJs'], 'var check = result; check');
    expect(saved['enabledCookieJar'], 1);
    expect(jsonDecode(saved['header']), {'Accept': 'audio/wav'});
    expect(saved['jsLib'], _engine['jsLib']);
    await tester.runAsync(() async {
      await expectLater(db.saveSpeech(original, _engine), throwsFormatException);
      expect((await db.speechEngines()).single, saved);
    });
  });
}
