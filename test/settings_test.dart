import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/settings.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('standalone settings expose page actions and back', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var backup = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'accent': 0xff0000ff, 'background': 0xffffffff, 'rows': [],
          'title': backup ? '备份恢复' : '主题设置',
          if (backup) ...{'help': '帮助', 'helpIcon': coverFixture()['image'], 'log': '日志'}
          else 'mode': '主题模式',
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    expect(find.text('主题设置'), findsOneWidget);
    await tester.tap(find.text('主题模式'));
    expect(calls.single.arguments, 'mode');
    await tester.pumpWidget(const SizedBox());
    backup = true;
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    expect(find.text('备份恢复'), findsOneWidget);
    await tester.tap(find.byTooltip('帮助'));
    expect(calls.last.arguments, 'help');
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日志'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, 'log');
    await tester.tap(find.byType(BackButton));
    expect(calls.last.method, 'back');
  });

  testWidgets('list and launcher choices commit only the selected stored value', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final choices = <Map>[];
    var closed = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
          'accent': 0xff0000ff, 'background': 0xffffffff, 'labels': {'cancel': '取消'},
          'rows': [
            {'title': '语言', 'key': 'language'},
            {'title': '图标', 'key': 'launcherIcon'},
          ],
        };
      }
      if (call.method == 'tap') {
        final launcher = call.arguments['key'] == 'launcherIcon';
        return {
          'title': '选项', 'value': launcher ? 'ic_launcher' : 'auto',
          'values': launcher ? ['ic_launcher', 'launcher1'] : ['auto', 'zh'],
          'entries': launcher ? ['Cobalt', 'Light'] : ['自动', '中文'],
          if (launcher) 'icons': [null, null],
        };
      }
      if (call.method == 'pickOption') {
        expect(call.arguments, {'title': '选项', 'items': ['自动', '中文'], 'selected': 0});
        return closed == 0 ? null : 1;
      }
      if (call.method == 'pickerClosed') closed++;
      if (call.method == 'choose') choices.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tap('语言');
    expect(choices, isEmpty);
    await tap('语言');
    await tap('图标');
    expect(find.text('取消'), findsNothing);
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('dismissPicker')), (_) {});
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsNothing);
    expect(choices, hasLength(1));
    await tap('图标');
    await tap('Light');
    expect(closed, 4);
    expect(choices, [
      {'key': 'language', 'value': 'zh'},
      {'key': 'launcherIcon', 'value': 'launcher1'},
    ]);
  });

  testWidgets('standalone choices share the current Flutter window and dismiss without writing', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final writes = <Map>[];
    var closed = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'config':
          return {
            'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
            'accent': 0xff0000ff, 'background': 0xffffffff, 'labels': {'cancel': '取消'},
            'title': '其他设置', 'rows': [{'title': '语言', 'key': 'language'}],
          };
        case 'tap':
          return {'title': '选择语言', 'entries': ['自动', '中文'], 'values': ['auto', 'zh'], 'value': 'auto'};
        case 'choose':
          writes.add(call.arguments);
        case 'pickerClosed':
          closed++;
        default:
          fail('Unexpected platform request ${call.method}');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    for (final action in ['取消', '中文']) {
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      expect(find.text('选择语言'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(closed, 2);
    expect(writes, [{'key': 'language', 'value': 'zh'}]);
  });

  testWidgets('theme names, image actions and blur are committed only on confirmation', (tester) async {
    const channel = MethodChannel('funread/settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'accent': 0xff0000ff, 'background': 0xffffffff, 'rows': [],
          'labels': {'name': '主题名', 'select': '选择', 'delete': '删除', 'blur': '模糊度',
            'ok': '确定', 'cancel': '取消', 'hint': '背景图模糊'},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SettingsPanel()));
    await tester.pumpAndSettle();
    Future<void> show(Map option, [String method = 'themeOption']) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, option)), null);
      await tester.pumpAndSettle();
    }
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await show({'key': 'web_dav_password', 'title': '密码', 'initial': 'test'}, 'edit');
    final password = tester.widget<TextField>(find.byType(TextField));
    expect(tester.getSize(find.byType(SingleChildScrollView)).width, 760);
    expect(password.enableIMEPersonalizedLearning, isFalse);
    expect(password.obscureText, isTrue);
    expect(password.enableSuggestions, isFalse);
    expect(password.controller!.text, 'test');
    await tester.enterText(find.byType(TextField), 'discard');
    await tap('取消');
    expect(calls, isEmpty);
    await show({'key': 'saveDayTheme'});
    await tap('取消');
    await show({'key': 'saveNightTheme'});
    await tester.enterText(find.byType(TextField), ' 夜间 😀 ');
    await tap('确定');
    expect(calls.single.arguments, {'key': 'saveNightTheme', 'name': ' 夜间 😀 '});
    const day = {'key': 'backgroundImage', 'blur': 9, 'selected': false};
    const night = {'key': 'backgroundImageNight', 'blur': 21, 'selected': true};
    await show(day);
    expect(find.text('删除'), findsNothing);
    await tap('模糊度');
    expect(find.text('9'), findsOneWidget);
    await tap('取消');
    await show(night);
    await tap('模糊度');
    expect(find.text('21'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(25);
    await tester.pumpAndSettle();
    await tap('确定');
    expect(calls.last.arguments, {'key': 'backgroundImageNight', 'value': 25});
    await show(night);
    await tap('删除');
    await show(day);
    await tap('选择');
    expect(calls.map((call) => call.method), ['saveTheme', 'blur', 'delete', 'select']);
    await show({'key': 'userAgent', 'initial': 'FunRead', 'title': 'UA'}, 'edit');
    await tester.enterText(find.byType(TextField), ' ');
    await tap('确定');
    expect(calls.last.method, 'edit');
    expect(calls.last.arguments, {'key': 'userAgent', 'value': ' '});
  });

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
