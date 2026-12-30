import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/library_rules.dart';
import 'package:funread_app_flutter/reader_theme.dart';
import 'package:funread_app_flutter/source_fields.dart';
import 'package:funread_app_flutter/source_login.dart';
import 'package:funread_app_flutter/source_session.dart';
import 'package:funread_app_flutter/speech_defaults.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('首次安装或旧版升级只补一次默认引擎，不覆盖已有引擎或恢复主动删除的条目', () async {
    final directory = await Directory.systemTemp.createTemp('speech-defaults-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await Library.open(directory.path, 'zh_CN');
    addTearDown(db.close);
    final custom = await db.saveSpeech(null, _engine);
    expect(custom['id'], greaterThan(0));
    final version = await installSpeechDefaults(db, null);
    expect(version, 6);
    final rows = await db.speechEngines();
    expect(rows.map((row) => row['id']), unorderedEquals([-100, -29, custom['id']]));
    expect(rows.singleWhere((row) => row['id'] == custom['id']), custom);
    final baidu = rows.singleWhere((row) => row['id'] == -100);
    expect(baidu['url'], startsWith('https://tts.baidu.com/'));
    await db.deleteSpeech(baidu);
    expect(await installSpeechDefaults(db, 5), version);
    expect(await db.speechEngines(), hasLength(2));
    await db.deleteSpeech(rows.singleWhere((row) => row['id'] == -29));
    expect(await installSpeechDefaults(db, version), isNull);
    expect(await installSpeechDefaults(db, 7), isNull);
    expect(await db.speechEngines(), [custom]);
  });

  test('仅升级完全匹配的旧版内置百度朗读地址，保留用户定义的请求、脚本和登录字段', () async {
    final defaults = (jsonDecode(await defaultRuleInput('httpTts')) as List).cast<Map>();
    final baidu = defaults.singleWhere((row) => row['id'] == -100);
    final old = {...baidu, 'url': baidu['url'].replaceFirst('https://', 'http://'), 'lastUpdateTime': 3};
    final changes = speechDefaultChanges([old], defaults).single;
    expect(changes.first, same(old));
    expect(changes.last, {...baidu, 'lastUpdateTime': 3});
    expect(old['url'], startsWith('http://'));
    for (final change in [
      {'name': '自定义'}, {'header': '{}'}, {'jsLib': 'var test;'}, {'enabledCookieJar': true},
      {'loginCheckJs': 'result'}, {'url': 'http://example.invalid'}, {'id': -11},
    ]) {
      final custom = {...old, ...change};
      expect(speechDefaultChanges([custom], defaults), isEmpty);
      expect(compatibleSpeechEngine(custom, defaults), same(custom));
    }
  });

  test('恢复 v1.3.1 备份只升级原版百度，遵守忽略项、删除记录和已发布版本', () async {
    final root = await Directory.systemTemp.createTemp('speech-restore-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final installed = await installSpeechDefaults(db, null);
    for (final row in await db.speechEngines()) {
      await db.deleteSpeech(row);
    }
    // Android bookshelf.json = [] and httpTTS.json containing the stock
    // Baidu engine and a user copy (id 9), both with lastUpdateTime 719.
    final backup = await File('${root.path}/backups/android/backup.zip').create(recursive: true);
    await backup.writeAsBytes(base64Decode(
        'UEsDBBQAAAAIAAAAIQApu0wNBAAAAAIAAAAOAAAAYm9va3NoZWxmLmpzb26LjgUAUEsDBBQAAAAIAAAAIQAsVFXeSQEAABMDAAAM'
        'AAAAaHR0cFRUUy5qc29u7VG7TsMwFP2VyINFRcij0KJG8sQEC6gNE0GRG19IaGJbiVNaosyIT4APYGBgh4GvoYLP4DYVDHwAE56O'
        'z8OPe84akgkS7PieZxPJCyAB8Z2P+7fV6yOxSV3mSKTG6MB1jamcKc9E7SSqcA0sTJ/XIlN2E0kLV0QKMKkSEQkQnxxPwojY39JU'
        'ieVGwCBrmis+5w7IRAk4HR9u/dpWGvgsxBt6vballRaY2JATDSCsbWvQs1zL9xDtoUNDyXZpUmeCdS+M0QtJGgsoFM3EgvkUj2Z9'
        'mnPJblKaGI2UFob5Q4/OVc4GlNfAhlRnBnFcQhUbfhmz7ocRiWSL40iUNCBNuNTrOXWSe83nqOS8MqdacANhth7ivj/q7EldlpgY'
        'o4AJD50g+TQHcaDULIMjXpLggucVtPamidFPDZ+3T6vnh/eXu/8e/rKH8y9QSwECFAMUAAAACAAAACEAKbtMDQQAAAACAAAADgAA'
        'AAAAAAAAAAAAgAEAAAAAYm9va3NoZWxmLmpzb25QSwECFAMUAAAACAAAACEALFRV3kkBAAATAwAADAAAAAAAAAAAAAAAgAEwAAAA'
        'aHR0cFRUUy5qc29uUEsFBgAAAAACAAIAdgAAAKMBAAAAAA=='));
    await db.restore(backup.path, exclude: ['httpTTS']);
    expect(await upgradeRestoredSpeech(db, {'httpTTS'}), '');
    expect(await db.speechEngines(), isEmpty);
    expect(await upgradeRestoredSpeech(db, {}), '');
    expect(await db.speechEngines(), isEmpty);
    expect((await db.restore(backup.path))['androidLocalPending'], 0);
    expect(await installSpeechDefaults(db, installed), isNull);
    expect(await upgradeRestoredSpeech(db, {'httpTTS'}), '');
    final before = await db.speechEngines();
    expect(before.map((row) => row['id']), [-100, 9]);
    expect(before.first['url'], startsWith('http://'));
    expect(await upgradeRestoredSpeech(db, {}), '');
    final after = await db.speechEngines();
    expect(after.first['url'], startsWith('https://tts.baidu.com/'));
    expect(after.first['lastUpdateTime'], greaterThan(before.first['lastUpdateTime']));
    expect(await db.importVersions('httpTts', after), [719, 719]);
    expect(after.last, before.last);
    expect(await upgradeRestoredSpeech(db, {}), '');
    expect(await db.speechEngines(), after);
  });

  test('批量导入失败保留登录，成功后仅清理被覆盖引擎的旧会话', () async {
    final root = await Directory.systemTemp.createTemp('speech-replace-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    await db.importRules('httpTts', [_engine, {..._engine, 'id': 55, 'name': '保留'}]);
    final rows = await db.speechEngines();
    final original = rows.singleWhere((engine) => engine['id'] == _engine['id']);
    final login = speechLoginSource(original)!;
    final other = speechLoginSource(rows.singleWhere((engine) => engine['id'] == 55))!;
    final target = Uri.parse('https://example.invalid/tts');
    await saveSession(login, 'sid=original');
    await saveSession(other, 'sid=other');
    final replacement = {..._engine, 'name': '已更新', 'lastUpdateTime': 203};
    await expectLater(saveImportedSpeech(db, [
      [original, replacement],
      [null, {..._engine, 'id': 26, 'url': 'http://example.invalid'}],
    ]), throwsFormatException);
    expect(await db.speechEngines(), rows);
    expect(await sourceCookie(login, target), 'sid=original');
    expect(await saveImportedSpeech(db, [[original, replacement]]), (saved: 1, cleared: true));
    expect(await sourceCookie(login, target), isNull);
    expect(await sourceCookie(other, target), 'sid=other');
    final current = (await db.speechEngines()).singleWhere((engine) => engine['id'] == _engine['id']);
    expect(await db.importVersions('httpTts', [current]), [203]);
    final updated = speechLoginSource(current)!;
    await saveSession(updated, 'sid=new');
    await expectLater(saveImportedSpeech(db, [[original, replacement]]), throwsFormatException);
    expect(await sourceCookie(updated, target), 'sid=new');
  });

  test('登录表单使用原版 Map.get 读取字段，删除旧引擎不能删除同编号的新登录', () async {
    final engine = {..._engine, 'loginUrl':
        'function login() { source.putLoginHeader({Cookie:"sid="+source.getLoginInfoMap().get("id")}); }'};
    final source = speechLoginSource(engine)!;
    final cookie = loginCookie(source, loginRows(engine['loginUi']), ['fixture'], null);
    expect(cookie, 'sid=fixture');
    final updated = {...engine, 'lastUpdateTime': 99};
    final login = speechLoginSource(updated)!;
    final target = Uri.parse('https://example.invalid/tts');
    await saveSession(source, cookie);
    expect(await sourceCookie(source, target), cookie);
    await saveSession(login, 'sid=new');
    await clearSpeechLogin(engine);
    expect(await sourceCookie(login, target), 'sid=new');
    await clearSpeechLogin(updated);
    expect(await sourceCookie(login, target), isNull);
  });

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

  testWidgets('朗读编辑器保存后留在原页，连续编辑及拷贝沿用本机编号，旧版本不可覆盖', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('speech-edit-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final original = (await tester.runAsync(() async {
      await db.importRules('httpTts', [_engine]);
      return (await db.speechEngines()).single;
    }))!;
    final login = speechLoginSource(original)!;
    final target = Uri.parse('https://example.invalid/tts');
    await saveSession(login, 'sid=fixture');
    final revisions = <Map>[];
    await tester.pumpWidget(MaterialApp(home: ReaderTheme(config: _colors, child: Builder(
      builder: (context) => TextButton(
        onPressed: () => editSpeechEngine(context, db, original, _colors, onSaved: revisions.add), child: const Text('编辑')),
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
    String? copied;
    platform.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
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
    for (final label in ['登录', '查看登录头', '删除登录头', '拷贝源', '粘贴源', '日志', '帮助']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('粘贴源'));
    await tester.pumpAndSettle();
    expect(text('name'), '新引擎');
    expect(text('concurrentRate'), '500');
    await tester.enterText(field('loginCheckJs'), 'var check = result; check');
    Future<void> save() async {
      await tester.tap(find.byTooltip('保存'));
      for (var i = 0; i < 100 && find.text('保存成功').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('保存成功'), findsOneWidget);
      expect(page, findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }
    await save();
    final saved = (await tester.runAsync(db.speechEngines))!.single;
    expect(revisions, [saved]);
    expect(await sourceCookie(login, target), isNull);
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
    await save();
    expect(revisions, [saved], reason: '未修改时不应重写版本或清除登录');
    await tester.enterText(field('name'), '待拷贝');
    for (final confirm in [false, true]) {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('拷贝源'));
      await tester.pumpAndSettle();
      expect(find.textContaining('登录凭据'), findsOneWidget);
      await tester.tap(find.text(confirm ? '复制' : '取消'));
      await tester.pumpAndSettle();
      if (!confirm) expect(copied, isNull);
    }
    final copy = jsonDecode(copied!);
    expect(copy['id'], -29);
    expect(copy['name'], '待拷贝');
    expect(copy['lastUpdateTime'], inInclusiveRange(1000000000000, 9999999999999));
    expect(copy['loginInfo'], isNull);
    expect(copied, isNot(contains('sid=fixture')));
    expect((await tester.runAsync(db.speechEngines))!.single, saved, reason: '拷贝草稿不触发保存');
    await save();
    final changed = (await tester.runAsync(db.speechEngines))!.single;
    expect(changed['name'], '待拷贝');
    expect(changed['id'], saved['id']);
    expect(changed['lastUpdateTime'], greaterThan(saved['lastUpdateTime']));
    expect(revisions, [saved, changed]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });
}
