import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/link_rule.dart';

void main() {
  testWidgets('封面设置按原版分组，启用、编辑已启用规则或恢复备份都会在确认前提示外发书名', (tester) async {
    const colors = {'primary': 0xff2435c8, 'text': 0xff212121, 'accent': 0xff105ffa,
      'background': 0xfff6f7fb, 'secondary': 0xff737373};
    const rule = {'searchUrl': 'https://example.invalid/?q={{key}}', 'coverRule': 'img@src', 'enable': true};
    const disabled = {'enable': false, 'searchUrl': '', 'coverRule': ''};
    final results = <Map?>[];
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Column(children: [
      for (final (title, current, restore) in [
        ('新建', disabled, false), ('编辑', rule, false), ('恢复', {...rule, 'enable': false}, true),
      ]) TextButton(onPressed: () async {
        results.add(await editCoverRule(context, colors, current, restore: restore));
      }, child: Text(title)),
    ])))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    final warning = find.textContaining('书名发给');
    await tap('新建');
    expect(warning, findsNothing);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(tester.getRect(find.byType(LinkRulePanel)), const Rect.fromLTRB(16, 177, 304, 463));
    expect(tester.getCenter(find.byType(Checkbox)), const Offset(48, 265));
    final fields = find.byType(TextField);
    expect(tester.getRect(fields.first), const Rect.fromLTWH(36, 284, 248, 57));
    expect(tester.getTopLeft(fields.last).dy - tester.getTopLeft(fields.first).dy, 60);
    expect(tester.widget<TextField>(fields.first).decoration!.alignLabelWithHint, isTrue);
    expect(tester.getCenter(find.text('默认')).dx, 54);
    expect(tester.getCenter(find.text('取消')).dx, 214);
    expect(tester.getCenter(find.text('确认')).dx, 266);
    await tap('启用');
    expect(warning.hitTestable(), findsOneWidget);
    expect(results, isEmpty);
    await tap('取消');
    expect(results, [null]);

    await tap('新建');
    await tester.enterText(fields.first, rule['searchUrl'] as String);
    await tester.enterText(fields.last, rule['coverRule'] as String);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(warning.hitTestable(), findsOneWidget);
    expect(results, [null]);
    await tap('确认');
    expect(results, [null, rule]);

    await tap('编辑');
    expect(warning.hitTestable(), findsOneWidget);
    await tap('启用');
    expect(warning, findsOneWidget);
    await tap('取消');
    await tap('恢复');
    expect(find.textContaining('确认后替换'), findsOneWidget);
    expect(warning.hitTestable(), findsOneWidget);
    expect(find.text('默认'), findsNothing);
    await tap('取消');
    expect(results, [null, rule, null, null]);
  });

  testWidgets('独立版封面规则用原版字段，恢复可取消，不携带额外请求头，默认操作清空规则', (tester) async {
    const original = {'searchUrl': 'https://example.invalid/?q={{key}}', 'coverRule': 'img@src', 'enable': true};
    const colors = {'primary': 0xff333333, 'text': 0xff111111, 'accent': 0xff0000ff, 'background': 0xffffffff};
    expect(coverRuleFields({...original, 'header': 'private'}), original);
    expect(coverRuleFields({...original, 'enable': 'true'}), isNull);
    expect(coverRuleFields({...original, 'searchUrl': '  '}), isNull);
    Map? saved;
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => Column(children: [
      for (final restore in [true, false]) TextButton(
        onPressed: () async => saved = await editCoverRule(context, colors, original, restore: restore),
        child: Text(restore ? '恢复' : '编辑'),
      ),
    ])))));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    await tap('恢复');
    expect(find.textContaining('确认后替换'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('搜索地址')).value, original['searchUrl']);
    expect(tester.getSemantics(find.bySemanticsLabel('封面规则')).value, original['coverRule']);
    expect(find.text('默认'), findsNothing);
    expect(find.text('img@src'), findsOneWidget);
    await tap('取消');
    expect(saved, isNull);
    await tap('恢复');
    await tap('启用');
    await tester.enterText(find.byType(TextField).last, '');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('封面规则'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '  ');
    await tap('确认');
    expect(find.textContaining('不能为空'), findsOneWidget);
    await tester.tap(find.text('确认').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'img@data-src');
    await tap('确认');
    expect(saved, {...original, 'enable': false, 'coverRule': 'img@data-src'});
    await tap('编辑');
    await tap('默认');
    expect(saved, isEmpty);
    expect(tester.takeException(), isNull);
  });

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
