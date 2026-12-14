import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/link_rule.dart';

void main() {
  testWidgets('cover search rule keeps the enabled flag, saves edits and restores defaults', (tester) async {
    const channel = MethodChannel('funread/coverRule');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'accent': 0xff0000ff, 'background': 0xffffffff,
          'labels': {'title': '封面', 'url': '搜索', 'rule': '规则', 'enable': '启用',
            'reset': '默认', 'cancel': '取消', 'ok': '确定'},
        };
      }
      if (call.method == 'load') return {'url': 'ci.invalid', 'rule': 'old', 'enable': true};
      if (call.method != 'height') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: LinkRulePanel(cover: true)));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.tap(find.byType(Checkbox));
    await tester.enterText(find.byType(TextField).last, 'img@src');
    await tester.tap(find.text('确定'));
    expect(calls.single.arguments, {'enable': false, 'url': 'ci.invalid', 'rule': 'img@src'});
    await tester.tap(find.text('默认'));
    expect(calls.map((c) => c.method), ['save', 'reset']);
  });

  testWidgets('upload rules keep edits separate from tests, clipboard and presets', (tester) async {
    const channel = MethodChannel('funread/uploadRule');
    const current = {'summary': '旧', 'url': 'http://ci.invalid/', 'rule': 'link', 'compress': false};
    const preset = {'summary': '预设', 'url': 'http://example.invalid/', 'rule': 'url', 'compress': true};
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'accent': 0xff0000ff, 'background': 0xffffffff,
          'current': current, 'defaults': [preset],
          'labels': {'title': '上传', 'url': '地址', 'rule': '规则', 'summary': '注释', 'compress': '压缩',
            'test': '测试', 'copy': '复制规则', 'paste': '粘贴', 'defaults': '默认', 'copyText': '复制',
            'more': '更多', 'cancel': '取消', 'ok': '确定'},
        };
      }
      if (call.method != 'height') calls.add(call);
      if (call.method == 'test') return 'CI result';
      if (call.method == 'paste') return current;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: LinkRulePanel()));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }
    Future<void> menu(String label) async {
      await tap(find.byType(PopupMenuButton<String>));
      await tap(find.text(label));
    }
    await menu('默认');
    await tap(find.text('预设'));
    await menu('复制规则');
    expect(calls.single.arguments, preset);
    await tap(find.text('测试'));
    expect(calls.last.arguments, preset);
    await tap(find.text('复制'));
    expect(calls.last.arguments, 'CI result');
    await menu('粘贴');
    await tester.enterText(find.byType(TextField).last, '雪 😀');
    await tap(find.byType(Checkbox));
    await tap(find.text('确定'));
    expect(calls.last.arguments, {...current, 'summary': '雪 😀', 'compress': true});
    expect(calls.map((c) => c.method), ['copy', 'test', 'copyText', 'paste', 'save']);
  });
}
