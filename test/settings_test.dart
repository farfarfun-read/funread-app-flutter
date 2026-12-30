import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart' show Library;
import 'package:funread_app_flutter/library_backup.dart' show editBackupPassword;
import 'package:funread_app_flutter/library_sources.dart' show OnlineSearch;
import 'package:funread_app_flutter/main.dart';
import 'package:funread_app_flutter/number_picker.dart';
import 'package:funread_app_flutter/settings.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('首开密码输入框按原版独立缩进，说明与操作按钮在窄屏各自留白', (tester) async {
    const colors = {'primary': 0xff2435c8, 'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa};
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => editBackupPassword(context, colors, firstOpen: true),
      child: const Text('设置'),
    )))));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final summary = tester.getRect(find.textContaining('本地密码用来'));
    final input = tester.getRect(find.byType(TextField));
    expect(summary.left, 24);
    expect(summary.right, 296);
    expect(input.left, 20);
    expect(input.right, 300);
    expect(input.top - summary.bottom, 9);
    expect(tester.getTopLeft(find.text('取消')).dy, greaterThan(input.bottom));
    final label = tester.widget<RichText>(find.descendant(of: find.text('取消'), matching: find.byType(RichText)));
    expect(label.text.style?.letterSpacing, 0);
    expect(label.text.style?.color, const Color(0xff105ffa));
    expect(find.text('清除密码'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var n = 0; n < 300 && !ready(); n++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ready(), isTrue, reason: tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' '));
    await tester.pumpAndSettle();
  }

  Future<File> launch(WidgetTester tester, [Map options = const {}, String? missingTitle]) async {
    final folder = Directory.systemTemp.createTempSync('funread-settings-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final prefs = File('${folder.path}/preferences.json')..writeAsStringSync(jsonEncode({
      'privacy': true, 'defaultFeeds': true, 'defaultToc': true, 'defaultDict': true,
      'language': 'zh', 'defaultHomePage': 'my', 'barElevation': 9, ...options,
    }));
    if (missingTitle != null) {
      await tester.runAsync(() async {
        final dir = await Directory('${folder.path}/databases').create();
        final db = await Library.open(dir.path, 'zh_CN');
        try {
          await db.elapsed(missingTitle, 1000, 61000);
        } finally {
          await db.close();
        }
      });
    }
    const provider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(provider, (_) async => folder.path);
    addTearDown(() => messenger.setMockMethodCallHandler(provider, null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Cached futures from a previous test belong to its fake async zone.
    rootBundle.evict('assets/strings/zh.json');
    rootBundle.evict('android/app/src/main/assets/defaultData/readConfig.json');
    rootBundle.evict('android/app/src/main/assets/defaultData/httpTTS.json');
    await tester.pumpWidget(const FunRead());
    final profile = find.byKey(const PageStorageKey('profile'));
    await waitFor(tester, () => profile.evaluate().isNotEmpty);
    expect(jsonDecode(prefs.readAsStringSync())['httpTtsVersion'], 6);
    await tester.dragUntilVisible(find.text('主题模式'), profile, const Offset(0, -200));
    await tester.pumpAndSettle();
    return prefs;
  }

  Future<void> tapVisible(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('阅读记录按已保存选项排序，书籍不在架时用标题打开搜索', (tester) async {
    const title = '已从书架移除的书';
    await launch(tester, {'recordSort': 2}, title);
    final profile = find.byKey(const PageStorageKey('profile'));
    await tester.dragUntilVisible(find.text('阅读记录'), profile, const Offset(0, -180));
    await tester.ensureVisible(find.text('阅读记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('阅读记录'));
    await waitFor(tester, () => find.text(title).evaluate().isNotEmpty);
    expect(find.text('最后阅读时间:'), findsOneWidget);
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckedPopupMenuItem<int>>(find.byType(CheckedPopupMenuItem<int>).at(2)).checked, true);
    await tester.tapAt(const Offset(4, 500));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await waitFor(tester, () => find.byType(OnlineSearch).evaluate().isNotEmpty &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty);
    expect(tester.widget<OnlineSearch>(find.byType(OnlineSearch)).term, title);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('独立版我的整行可切换主题，工具栏切换日夜，数字滚轮取消和恢复默认', (tester) async {
    final prefs = await launch(tester);
    Future<void> tap(String label) => tapVisible(tester, label);
    await tap('主题模式');
    expect(find.text('亮色主题'), findsOneWidget);
    expect(find.text('E-Ink(墨水屏)'), findsOneWidget);
    await tap('暗色主题');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['themeMode'] == '2');
    await tap('主题设置');
    await tap('主题模式');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['themeMode'] == '1');
    await tap('导航栏阴影');
    expect(find.byType(ReaderNumberPicker), findsOneWidget);
    await tap('取消');
    expect(jsonDecode(prefs.readAsStringSync())['barElevation'], 9);
    await tap('导航栏阴影');
    await tap('默认');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['barElevation'] == 4);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('320dp 放大字号下，长主题名保留标题位置，设置行能切换编码和确认压缩数据库', (tester) async {
    final prefs = await launch(tester, {'fontScale': 16, 'themeMode': '3'});
    final label = find.text('E-Ink(墨水屏)');
    expect(tester.getSize(label).width, lessThanOrEqualTo(160));
    expect(tester.getSize(find.text('主题模式')).width, greaterThan(0));
    await tester.dragUntilVisible(find.text('其它设置'), find.byKey(const PageStorageKey('profile')), const Offset(0, -220));
    await tapVisible(tester, '其它设置');
    await tester.dragUntilVisible(find.text('书籍保存位置'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '书籍保存位置');
    expect(find.text('选择保存书籍的文件夹'), findsOneWidget);
    expect(find.text('手动输入'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(jsonDecode(prefs.readAsStringSync()), isNot(contains('defaultBookTreeUri')));
    await tester.dragUntilVisible(find.text('校验设置'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '校验设置');
    await tester.enterText(find.byType(TextField), '800');
    await tapVisible(tester, '详情');
    await tapVisible(tester, '确认');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['checkSource']?['seconds'] == '800');
    expect(find.text('校验超时：800秒\n校验项目： 搜索 发现'), findsOneWidget);
    await tester.dragUntilVisible(find.text('漫画保留数量'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '漫画保留数量');
    final picker = tester.widget<ReaderNumberPicker>(find.byType(ReaderNumberPicker));
    expect([picker.config['min'], picker.config['max'], picker.config['value']], [0, 999, 0]);
    await tester.tap(find.descendant(of: find.byType(ReaderNumberPicker), matching: find.text('0')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7');
    await tapVisible(tester, '确认');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['imageRetainNum'] == 7);
    await tester.dragUntilVisible(find.text('全程响应耳机按键'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '全程响应耳机按键');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['mediaButtonOnExit'] == false);
    await tester.dragUntilVisible(find.text('耳机按键启动朗读'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '耳机按键启动朗读');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['readAloudByMediaButton'] == true);
    await tester.dragUntilVisible(find.text('忽略音频焦点'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '忽略音频焦点');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['ignoreAudioFocus'] == true);
    await tester.dragUntilVisible(find.text('自动清除过期搜索数据'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '自动清除过期搜索数据');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['autoClearExpired'] == false);
    await tester.dragUntilVisible(find.text('漫画浏览'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '漫画浏览');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['showMangaUi'] == false);
    await tester.dragUntilVisible(find.text('清理缓存'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '清理缓存');
    expect(find.textContaining('保留离线下载、本地书籍和手动修改。\n是否确认删除？'), findsOneWidget);
    await tapVisible(tester, '否');
    await tester.dragUntilVisible(find.text('压缩数据库'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '压缩数据库');
    await tapVisible(tester, '否');
    expect(find.text('成功'), findsNothing);
    await tapVisible(tester, '压缩数据库');
    await tester.tap(find.widgetWithText(TextButton, '确认'));
    await waitFor(tester, () => find.text('成功').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(find.text('导出编码'), find.byType(ListView), const Offset(0, -220));
    await tapVisible(tester, '导出编码');
    await tapVisible(tester, 'GBK');
    await waitFor(tester, () => jsonDecode(prefs.readAsStringSync())['exportCharset'] == 'GBK');
    await tester.pumpWidget(const SizedBox());
  });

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
