import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/qr_actions.dart';
import 'package:funread_app_flutter/source_fields.dart';
import 'package:funread_app_flutter/source_share.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Temp extends PathProviderPlatform {
  _Temp(this.directory);
  final Directory directory;

  @override
  Future<String?> getTemporaryPath() async => directory.path;
}

Future<void> _menu(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('更多菜单'));
  await tester.pumpAndSettle();
  final item = find.widgetWithText(PopupMenuItem<String>, label);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  test('来源输出只保留 Android 实体字段，补全整数和布尔默认值，不带运行时信息或空规则字段', () {
    final text = sourceEditorText({
      'bookSourceName': '书\u2028名',
      'bookSourceUrl': 'https://example.invalid',
      'ruleSearch': {'bookList': 'li', 'name': null, '#session': 'private', 'variable': 'private'},
      'ruleReview': '{"reviewUrl":"https://example.invalid/comment","cookies":"private"}',
      'enabled': 0,
      '#revision': 'private',
      #session: 'private',
      'variable': 'private',
      'token': 'private',
      'loginInfo': 'private',
    }, false);
    expect(text, startsWith('{\n  "bookSourceUrl": "https://example.invalid",\n'));
    expect(text, contains(r'书\u2028名'));
    expect(text, isNot(contains('private')));
    final row = jsonDecode(text);
    expect(row['enabled'], isFalse);
    expect(row['respondTime'], 180000);
    expect(row['ruleSearch'], {'bookList': 'li'});
    expect(row['ruleReview'], {'reviewUrl': 'https://example.invalid/comment'});
    final rss = jsonDecode(sourceEditorText({'enableJs': 0, 'loadWithBaseUrl': 1, 'ruleContent': 'body'}, true));
    expect(rss['enableJs'], isFalse);
    expect(rss['loadWithBaseUrl'], isTrue);
    expect(rss['ruleContent'], 'body');
    expect(rss['articleStyle'], 0);
    expect(rss['sourceIcon'], '');
    expect(rss.containsKey('respondTime'), isFalse);
  });

  final shared = <Map>[], copied = <String>[];
  setUp(() {
    shared.clear();
    copied.clear();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'share');
      shared.add(call.arguments);
      return '';
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text']);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  for (final rss in [false, true]) {
    testWidgets('未保存的来源可复制、字符串分享及 640px 二维码回读，均不写库 rss=$rss', (tester) async {
      final previous = PathProviderPlatform.instance;
      final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('source-qr-')))!;
      PathProviderPlatform.instance = _Temp(directory);
      addTearDown(() {
        PathProviderPlatform.instance = previous;
        return directory.delete(recursive: true);
      });
      final name = rss ? 'sourceName' : 'bookSourceName';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      final draft = {
        key: 'https://example.invalid', name: '修改前', 'lastUpdateTime': 57,
        'variable': 'private', 'loginInfo': 'private', '#revision': 'private', 'cookies': 'private',
      };
      await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
        original: draft, rss: rss, persist: (_, _) async => fail('分享不应保存'),
      )));
      await tester.enterText(find.byKey(ValueKey((0, name))), '未保存😄');
      await _menu(tester, '拷贝源');
      final text = copied.single;
      expect(text, isNot(contains('private')));
      final row = jsonDecode(text);
      expect(row[name], '未保存😄');
      expect(row['lastUpdateTime'], 57);
      expect(pastedSource(text, rss)[key], draft[key]);
      await _menu(tester, '字符串分享');
      expect(shared.single, {'title': '分享', 'subject': '分享', 'text': text});
      await _menu(tester, '二维码分享');
      for (var i = 0; i < 160 && shared.length < 2; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(shared, hasLength(2));
      final params = shared.last;
      expect(params['title'], rss ? '分享 RSS 源' : '分享书源');
      expect(params['mimeTypes'], ['image/png']);
      final file = File(params['paths'].single);
      expect(file.path, startsWith('${directory.path}/'));
      expect(file.path, endsWith('/qr.png'));
      await tester.runAsync(() async {
        final bytes = await file.readAsBytes();
        expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        final data = ByteData.sublistView(bytes);
        expect((data.getUint32(16), data.getUint32(20)), (640, 640));
        expect(await scanImageCode(bytes), text);
      });
      expect(find.text('未保存😄'), findsOneWidget);
    });
  }

  testWidgets('有请求头和私有参数先确认，取消不分享，超长二维码不回显原文', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
      original: const {
        'sourceName': '书讯',
        'sourceUrl': 'https://feed.invalid?q=1&token=synthetic',
        'header': '{"Authorization":"test-header"}',
        'cookies': 'cached-session',
      },
      rss: true, save: (_) async => fail('分享不保存'),
    )));
    for (final action in ['拷贝源', '字符串分享', '二维码分享']) {
      await _menu(tester, action);
      expect(find.textContaining('私有地址'), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('test-header')), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(shared, isEmpty);
      expect(copied, isEmpty);
    }
    await _menu(tester, '字符串分享');
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(jsonDecode(shared.single['text'])['header'], '{"Authorization":"test-header"}');
    expect(shared.single['text'], isNot(contains('cached-session')));
    await tester.enterText(find.byKey(const ValueKey((0, 'sourceName'))), '雪' * 3000);
    await _menu(tester, '二维码分享');
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(find.text('文字太多，生成二维码失败'), findsOneWidget);
    expect(find.descendant(of: find.byType(SnackBar), matching: find.textContaining('test-header')), findsNothing);
    expect(shared, hasLength(1));
  });
}
