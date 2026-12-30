import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/direct_link.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/link_rule.dart';
import 'package:funread_app_flutter/share_json.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:mime/mime.dart';

final class _RealHttp extends HttpOverrides {}

class _CaptureBackup extends Fake implements Library {
  final entries = <Map>[];
  @override
  Future<String> backup(Map settings) async {
    entries.add(settings);
    throw const FormatException('停止在写入文件之前');
  }
}

DirectLinkRule sample(String base, {bool compressed = false, String pattern = r'$.msg'}) => DirectLinkRule.fromJson({
  'uploadUrl': '$base,{"method":"POST","body":{"book":"fileRequest","tag":"hello"},"type":"multipart/form-data"}',
  'downloadUrlRule': pattern, 'summary': '本地上传示例', 'compress': compressed,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cover = {'enable': false, 'searchUrl': 'https://example.invalid/?q={{key}}', 'coverRule': 'img@src'};
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    rootBundle.evict('android/app/src/main/assets/defaultData/directLinkUpload.json');
  });

  test('原版三个内置规则可生成上传参数和解析地址，JS 仅处理已有响应', () async {
    final presets = await DirectLinkRule.defaults();
    expect(await DirectLinkRule.configured(), isNull);
    expect(presets.length, 3);
    expect((await DirectLinkRule.load()).fields, presets.first.fields);
    for (final rule in presets) {
      final plan = await rule.request();
      expect(plan.part, 'file');
      expect(plan.fields, isEmpty);
      expect(DirectLinkRule.fromFields(rule.fields).toJson(), rule.toJson());
      final url = await uploadedLink(plan.target, '{"data":"demo","msg":"https://example.org/data.json"}', rule.rule);
      expect(url, switch (plan.target.host) {
        'sy.nyasama.net' => 'https://shuyuan.nyasama.net/shuyuan/demo',
        'sy.mgz6.com' => 'https://shuyuan.mgz6.com/shuyuan/demo',
        _ => 'https://example.org/data.json',
      });
      await expectLater(uploadedLink(plan.target, '{}', rule.rule), throwsFormatException);
    }
    final base = Uri.parse('https://example.org');
    await expectLater(uploadedLink(base, '{"msg":"file:///private"}', r'$.msg'), throwsFormatException);
    await expectLater(uploadedLink(base, '{}', "@js:java.ajax('/more')"), throwsFormatException);
    final rule = sample('https://example.org', compressed: true);
    await rule.save();
    expect((await DirectLinkRule.load()).toJson(), rule.toJson());
  });

  test('两种 ZIP 备份只传递显式选中的直链和封面规则，忽略设置时不恢复，普通偏好不携带地址', () async {
    final root = await Directory.systemTemp.createTemp('direct-link-backup-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    final rule = sample('https://example.invalid/share', compressed: true);
    final selected = {'directLinkUploadRule': rule.toJson(), 'coverRule': cover};
    expect(await db.legacyCoverRule(), isNull);
    expect(portableSettings(selected), isEmpty);
    final defaults = androidBackupSettings({...selected, 'bitmapCacheSize': 32}, [{}]);
    expect(defaults, isNot(contains('directLinkUploadRule')));
    expect(defaults, isNot(contains('coverRule')));
    expect(defaults['xml'], isNot(contains('bitmapCacheSize')));
    for (final legacy in [false, true]) {
      final path = legacy ? await db.backupAndroid({'xml': '<map/>', ...selected}) : await db.backup(selected);
      final skipped = await db.restore(path, exclude: ['settings']);
      expect(skipped['settings'], isNot(contains('directLinkUploadRule')));
      expect(skipped['settings'], isNot(contains('coverRule')));
      final result = await db.restore(path);
      expect(result['settings']['directLinkUploadRule'], rule.toJson());
      expect(result['settings']['coverRule'], cover);
      expect(await DirectLinkRule.configured(), isNull);
    }
  });

  testWidgets('直链和封面规则独立勾选，下一次备份仍默认关闭', (tester) async {
    final rule = sample('https://example.invalid/share');
    await rule.save();
    final db = _CaptureBackup();
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      colors: const {'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa},
      library: db, directory: Directory('unused'),
      settings: const {'bitmapCacheSize': 32, 'coverRule': {...cover, 'header': 'private'}}, onSettings: (_) async {},
    )));
    await tester.pumpAndSettle();
    for (final (include, includeCover) in [(false, false), (true, false), (false, true), (false, false)]) {
      await tester.dragUntilVisible(find.text('备份'), find.byType(ListView).first, const Offset(0, -150));
      await tester.pumpAndSettle();
      await tester.tap(find.text('备份'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本地分享 ZIP'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final option = find.widgetWithText(CheckboxListTile, '包含自定义直链上传规则');
      final imageOption = find.widgetWithText(CheckboxListTile, '包含自定义封面规则');
      expect(tester.widget<CheckboxListTile>(option).value, false);
      expect(tester.widget<CheckboxListTile>(imageOption).value, false);
      expect(find.textContaining('明文写入 ZIP'), findsOneWidget);
      if (include || includeCover) {
        final requested = include ? option : imageOption;
        await tester.ensureVisible(requested);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(requested);
        await tester.pump();
      }
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(db.entries.last['directLinkUploadRule'], include ? rule.toJson() : null);
      expect(db.entries.last['coverRule'], includeCover ? cover : null);
      expect(db.entries.last, isNot(contains('bitmapCacheSize')));
    }
    expect(db.entries.length, 4);
  });

  testWidgets('恢复直链配置先展示规则，保留或取消不覆盖，确认保存后才替换', (tester) async {
    final previous = sample('https://example.invalid/previous');
    final incoming = sample('https://example.invalid/incoming', compressed: true);
    await previous.save();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => restoreDirectLinkRule(context, incoming.toJson()), child: const Text('恢复'),
    )))));
    for (final save in [false, true]) {
      await tester.tap(find.text('恢复'));
      await tester.pumpAndSettle();
      expect(find.textContaining('example.invalid/incoming'), findsOneWidget);
      expect((await DirectLinkRule.load()).toJson(), previous.toJson());
      await tester.tap(find.text(save ? '恢复上传规则' : '保留当前规则'));
      await tester.pumpAndSettle();
      expect((await DirectLinkRule.load()).toJson(), save ? incoming.toJson() : previous.toJson());
    }
  });

  test('旧版 ACache 规则仅从私有文件恢复，忽略文件链接、无效输入和非法表单', () async {
    final root = await Directory.systemTemp.createTemp('direct-link-');
    addTearDown(() => root.delete(recursive: true));
    const key = 'directLinkUploadRule.json';
    final hash = key.codeUnits.fold(0, (value, unit) => (value * 31 + unit).toSigned(32));
    final file = await File('${root.path}/ACache/$hash').create(recursive: true);
    final config = sample('https://example.org/upload').toJson();
    await file.writeAsString(jsonEncode(config));
    expect((await DirectLinkRule.legacy(root))?.toJson(), config);
    final moved = await file.rename('${root.path}/private');
    await Link(file.path).create(moved.path);
    expect(await DirectLinkRule.legacy(root), isNull);
    for (final key in ['uploadUrl', 'downloadUrlRule', 'summary']) {
      expect(() => DirectLinkRule.fromJson({...config, key: '  '}), throwsFormatException);
    }
    for (final raw in [
      'file:///etc/a,{"body":{"file":"fileRequest"}}',
      'https://user:pass@example.org,{"body":{"file":"fileRequest"}}',
      'https://example.org,{"method":"GET","body":{"file":"fileRequest"}}',
      'https://example.org,{"body":{"file":"fileRequest","extra":"fileRequest"}}',
      'https://example.org,{"body":{"file":"other"}}',
      'https://example.org,{"body":{"file\\nnew":"fileRequest"}}',
      'https://example.org,{"body":{"file":"fileRequest"},"type":"text/plain"}',
    ]) {
      await expectLater(DirectLinkRule.fromJson({...config, 'uploadUrl': raw}).request(), throwsFormatException);
    }
  });

  test('直链公开副本中没有源变量、登录信息、动态请求头和私有令牌，保留文件原件', () {
    final source = {
      'bookSourceUrl': 'https://example.org', 'bookSourceName': '示例', 'variable': 'private', 'loginInfo': 'private',
      '#variable': 'private', 'API_KEY': 'private', 'Refresh-Token': 'private', 'Header': {'Cookie': 'private'},
      'header': jsonEncode({'User-Agent': 'mobile', 'Cookie': 'private', 'Authorization': 'private',
          'Accept': '<js>private</js>', 'Accept-Language': {'hidden': 'private'}}),
    };
    final original = utf8.encode(jsonEncode([source, {'sourceUrl': 'https://example.org/rss', 'header': '<js>private</js>'}]));
    final cleaned = utf8.decode(publicSourceJson(original));
    expect(cleaned, isNot(contains('private')));
    expect(cleaned, contains('mobile'));
    expect(cleaned, contains('示例'));
    expect(utf8.decode(original), contains('private'));
  });

  test('本地环回验证 JSON、ZIP、拒绝重定向和取消时零请求，下载直链支持压缩包', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final requests = <String>[];
    final types = <String>[];
    final files = <Uint8List>[];
    server.listen((event) async {
      requests.add(event.uri.path);
      final response = event.response;
      if (event.method == 'GET') {
        response.add(files.last);
      } else {
        expect(event.method, 'POST');
        expect(event.headers.value('cookie'), isNull);
        expect(event.headers.value('authorization'), isNull);
        final boundary = event.headers.contentType!.parameters['boundary']!;
        final parts = MimeMultipartTransformer(boundary).bind(event);
        await for (final part in parts) {
          final disposition = part.headers['content-disposition']!;
          final data = Uint8List.fromList(await part.expand((chunk) => chunk).toList());
          if (disposition.contains('name="tag"')) {
            expect(utf8.decode(data), 'hello');
          } else {
            expect(disposition, contains('name="book"'));
            types.add(part.headers['content-type']!);
            expect(disposition, contains(types.last == 'application/zip' ? 'test.json.zip' : 'test.json'));
            files.add(data);
          }
        }
        if (event.uri.path == '/redirect') {
          response.statusCode = 307;
          response.headers.set(HttpHeaders.locationHeader, '$base/retry');
        } else {
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode({'msg': '$base/result'}));
        }
      }
      await response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final raw = utf8.encode('{}');
      final rule = sample('$base/upload');
      expect(await rule.upload('test.json', raw, confirm: (_) async => false), isNull);
      expect(requests, isEmpty);
      await expectLater(rule.upload('../test.json', raw, confirm: (_) async => true), throwsFormatException);
      for (final zip in [false, true]) {
        final link = await sample('$base/upload', compressed: zip).upload('test.json', raw, confirm: (target) async {
          expect(target.toString(), '$base/upload');
          return true;
        });
        expect(link, '$base/result');
        expect(await sourceJson(link!), '{}');
      }
      expect(types, ['application/json', 'application/zip']);
      expect(files.first, raw);
      expect(await sharedJsonArchive(files.last), raw);
      await expectLater(sample('$base/redirect').upload('test.json', raw, confirm: (_) async => true), throwsFormatException);
      expect(requests, ['/upload', '/result', '/upload', '/result', '/redirect']);
    }, _RealHttp());
  });

  testWidgets('八种语言的上传和备份提示随界面语言变化，取消后不替换规则，也不展示地址参数', (tester) async {
    final rule = sample('http://127.0.0.1:1/upload?key=secret');
    final original = sample('https://example.invalid/upload');
    await original.save();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final locale in ['zh', 'zh_TW', 'zh_HK', 'en', 'es', 'pt', 'ja', 'vi']) {
      final Map<String, dynamic> labels = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      for (final key in [
        'audio_play_mode', 'share_file', 'upload_cleartext', 'upload_test_scope', 'upload_redaction',
        'upload_public_warning', 'upload_preview', 'upload_preview_action', 'upload_confirm',
        'upload_backup_include', 'upload_backup_plain', 'upload_restore_warning', 'upload_keep',
        'upload_restore', 'upload_unreadable', 'upload_paste_error', 'upload_rule_error', 'upload_result',
        'upload_kept', 'upload_restored', 'upload_skipped', 'upload_storage_error',
      ]) {
        expect(labels[key], isNotEmpty, reason: '$locale: $key');
      }
      String? result;
      await tester.pumpWidget(AppLabels(labels: labels, child: MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => Column(children: [
          TextButton(onPressed: () async {
            result = await confirmDirectLink(context, rule, 'test.json', utf8.encode('{}'));
          }, child: const Text('test')),
          TextButton(onPressed: () async {
            result = await restoreDirectLinkRule(context, rule.toJson());
          }, child: const Text('restore')),
        ]),
      )))));
      Future<void> tap(String title) async {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
      }
      await tap('test');
      expect(find.text('http://127.0.0.1:1/upload'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      expect(find.text(labels['upload_cleartext']), findsOneWidget);
      expect(find.text(labels['upload_test_scope']), findsOneWidget);
      expect(find.text(labels['upload_confirm']), findsOneWidget);
      await tap(labels['cancel']);
      expect(result, isNull);
      await tap('restore');
      expect(find.text(labels['upload_restore_warning']), findsOneWidget);
      await tap(labels['upload_keep']);
      expect(result?.trim(), labels['upload_kept']);
      expect((await DirectLinkRule.load()).url, original.url);
    }
  });

  testWidgets('独立版直链配置恢复预设、编辑与取消，直链上传必须先显示目标和可检查内容', (tester) async {
    const colors = {'primary': 0xff345678, 'accent': 0xff336699, 'text': 0xff111111, 'background': 0xffffffff};
    final rule = sample('https://example.invalid/upload');
    await rule.save();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Column(children: [
      TextButton(onPressed: () => editDirectLinkRule(context, colors), child: const Text('设置')),
      TextButton(onPressed: () => shareJson(context, 'books.json', utf8.encode('[{"name":"雪"}]'), '书单'),
          child: const Text('分享')),
    ])))));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    Future<void> waitFor(String text) async {
      for (var i = 0; i < 120 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pumpAndSettle();
      }
      expect(find.text(text), findsOneWidget);
    }
    await tap('设置');
    await waitFor('直链上传配置');
    expect(find.byType(TextField), findsNWidgets(3));
    await tap('测试');
    await waitFor('确认上传');
    expect(find.text('https://example.invalid/upload'), findsOneWidget);
    expect(find.text('测试只上传内容为 {} 的示例文件。'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tap('导入默认规则');
    await tap('喵公子网盘②(有效期7天)');
    await tap('取消');
    expect((await DirectLinkRule.load()).fields, rule.fields);
    await tap('设置');
    await waitFor('直链上传配置');
    await tester.enterText(find.byType(TextField).last, '新注释');
    await tap('确认');
    expect((await DirectLinkRule.load()).summary, '新注释');
    await tap('分享');
    await tap('上传 URL');
    await waitFor('确认上传');
    await tap('查看上传内容');
    expect(find.text('[{"name":"雪"}]'), findsOneWidget);
    await tap('确认');
    await tap('取消');
    expect(find.text('导出成功'), findsNothing);
  });
}
