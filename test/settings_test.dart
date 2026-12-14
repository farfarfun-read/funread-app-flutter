import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/settings.dart';

void main() {
  testWidgets('settings dispatch native actions, restore holds and switch changes by preference key', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
          'accent': 0xff0000ff, 'background': 0xffffffff, 'divider': 0xffdddddd,
          'rows': [
            {'title': '配置'},
            {'title': '主色', 'key': 'colorPrimary', 'color': 0xff0000ff},
            {'title': '语言', 'key': 'language', 'entry': '跟随系统'},
            {'title': '恢复', 'key': 'web_dav_restore', 'hold': true},
            {'title': '同步', 'key': 'syncBookProgress', 'checked': false},
            {'title': '不可用', 'key': 'syncBookProgressPlus', 'checked': false, 'enabled': false},
            {'title': '密码', 'key': 'web_dav_password', 'description': '******'},
          ],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    expect(find.text('******'), findsOneWidget);
    await tester.tap(find.text('主色'));
    await tester.tap(find.text('跟随系统'));
    await tester.longPress(find.text('恢复'));
    await tester.tap(find.text('恢复'));
    await tester.tap(find.text('同步'));
    await tester.tap(find.text('不可用'));
    expect(calls.map((call) => call.method), ['tap', 'tap', 'hold', 'tap', 'toggle']);
    expect(calls.map((call) => call.arguments['key']),
      ['colorPrimary', 'language', 'web_dav_restore', 'web_dav_restore', 'syncBookProgress']);
    expect(calls.last.arguments['value'], isTrue);
  });

  testWidgets('welcome image actions and switches address the right theme', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
          'accent': 0xff0000ff, 'background': 0xffffffff, 'divider': 0xffdddddd,
          'labels': {'delete': '删除', 'select': '选择图片'},
          'rows': [
            {'title': '白天'},
            {'key': 'welcomeImagePath', 'title': '背景图', 'description': 'day.png', 'selected': true},
            {'key': 'welcomeShowText', 'title': '文字', 'description': '说明', 'checked': true, 'enabled': true},
            {'title': '夜间'},
            {'key': 'welcomeImagePathDark', 'title': '背景图', 'description': '选择图片', 'selected': false},
            {'key': 'welcomeShowTextDark', 'title': '文字', 'description': '说明', 'checked': true, 'enabled': false},
          ],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文字').last);
    expect(calls, isEmpty);
    await tester.tap(find.text('文字').first);
    expect(calls.single.arguments, {'key': 'welcomeShowText', 'value': false});
    await tester.tap(find.text('背景图').last);
    expect(calls.last.arguments, {'key': 'welcomeImagePathDark'});
    await tester.tap(find.text('day.png'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'key': 'welcomeImagePath'});
    expect(calls.map((c) => c.method), ['toggle', 'select', 'delete']);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('rows', [
        {'key': 'welcomeImagePathDark', 'title': '背景图', 'description': 'dark.png', 'selected': true},
      ])), null);
    await tester.pumpAndSettle();
    expect(find.text('dark.png'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('rows', [
        {'key': 'coverRule', 'title': '封面规则', 'description': '编辑规则'},
        {'key': 'coverShowName', 'title': '显示书名', 'description': '说明', 'checked': false, 'enabled': true},
        {'key': 'coverShowAuthor', 'title': '显示作者', 'description': '说明', 'checked': true, 'enabled': false},
      ])), null);
    await tester.pumpAndSettle();
    final author = tester.widget<Switch>(find.byType(Switch).last);
    expect(author.value, isTrue);
    expect(author.onChanged, isNull);
    await tester.tap(find.text('封面规则'));
    expect(calls.last.method, 'coverRule');
    expect(calls.last.arguments, {'key': 'coverRule'});
  });
}
