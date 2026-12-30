import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/restore_ignore.dart';

class _Library extends Fake implements Library {}

void main() {
  Future<Directory> root() async {
    final dir = await Directory.systemTemp.createTemp('funread-restore-ignore-');
    addTearDown(() => dir.delete(recursive: true));
    return dir;
  }

  test('仅从本机原版文件读取八项布尔值，拒绝链接、损坏和超长内容', () async {
    final dir = await root();
    final file = await File('${dir.path}/files/restoreIgnore.json').create(recursive: true);
    const flags = {'readConfig': true, 'localBook': false};
    final json = jsonEncode({...flags, 'threadCount': 'true', 'other': true, 'password': 'secret'});
    await file.writeAsString(json);
    expect(await legacyRestorePreferences(dir), flags);
    for (final bad in ['{', '[]', json + ' ' * 8192]) {
      await file.writeAsString(bad);
      expect(await legacyRestorePreferences(dir), isEmpty);
    }
    final other = await file.rename('${file.path}.other');
    await other.writeAsString(json);
    await Link(file.path).create(other.path);
    expect(await legacyRestorePreferences(dir), isEmpty);
  });

  test('原版导出按本机勾选过滤 XML，阅读和主题 JSON 仍可在其他设备恢复', () {
    final settings = {
      'restoreIgnoreConfig': {for (final key in restorePreferences.keys) key: true},
      'themeMode': '2', 'dayPalette': {'primary': 0xffffffff}, 'nightPalette': {'bottom': 0xff123456},
      'coverShowAuthorN': true, 'useDefaultCover': false, 'layout': 4, 'sort': 1,
      'showRss': true, 'threadCount': 10, 'bitmapCacheSize': 32,
      'fontSize': 26, 'readingStyle': {
        'hideStatusBar': true, 'hideNavigationBar': true, 'seconds': 10, 'taps': defaultTaps(), 'ttsTimer': 19,
      },
      'themeConfig': [
        {'themeName': '雪', 'primaryColor': '#ffffff', 'accentColor': '#aaaaaa', 'backgroundColor': '#eeeeee'},
      ],
    };
    final zip = androidBackupSettings(settings, [{}]);
    expect(zip['readConfig'].first['textSize'], 26);
    expect(zip['shareReadConfig']['textSize'], 26);
    expect(zip['themeConfig'].single['themeName'], '雪');
    expect(zip['xml'], contains('ttsTimer'));
    expect(zip['xml'], contains('bookshelfSort'));
    expect(jsonEncode(zip), isNot(contains('restoreIgnore')));
    expect(portableSettings(settings), isNot(contains('restoreIgnoreConfig')));
    for (final key in ['themeMode', 'colorPrimary', 'colorBottomBackgroundNight', 'coverShowAuthorN',
        'useDefaultCover', 'bookshelfLayout', 'showRss', 'threadCount', 'bitmapCacheSize', 'readStyleSelect',
        'shareLayout', 'hideStatusBar', 'hideNavigationBar', 'autoReadSpeed', 'clickAction']) {
      expect(zip['xml'], isNot(contains(key)), reason: key);
    }
  });

  for (final android in [false, true]) {
    test('恢复时仅跳过所选项，保留本机字体与在线书，导入独立阅读偏好和主题列表 (Android=$android)', () async {
      final dir = await root();
      final source = await Library.open(dir.path, 'zh_CN');
      addTearDown(source.close);
      final local = await File('${dir.path}/books/one/book.txt').create(recursive: true);
      await local.writeAsString('第一章\n风雪');
      await source.importLocal(local.path, '冬.txt');
      const origin = 'https://example.invalid';
      await source.importSources(false, false, [{'bookSourceUrl': origin, 'bookSourceName': '书源'}]);
      final site = await source.source(false, origin);
      await source.onlineBook({
        'origin': origin, 'bookUrl': '$origin/book', 'tocUrl': '$origin/toc', 'name': '春雨', 'author': '水',
      }, [
        {'url': '$origin/1', 'title': '第一章', 'vip': false, 'pay': false, 'volume': false},
      ], site['lastUpdateTime']);
      await File('${dir.path}/reader-font').writeAsString('original font');
      await File('${dir.path}/dayCover').writeAsString('original cover');
      final settings = {
        'readingStyle': {'font': 3, 'systemFont': 2, 'hideStatusBar': true, 'seconds': 15, 'ttsTimer': 19, 'brightness': 98},
        'fontSize': 32, 'themeMode': '2', 'night': true, 'dayPalette': {'primary': 0xffaabbcc},
        'themeConfig': [
          {'themeName': '雪', 'primaryColor': '#ffffff', 'accentColor': '#aaaaaa', 'backgroundColor': '#eeeeee'},
        ],
        'layout': 2, 'sort': 1, 'dayCover': true, 'coverShowName': false, 'showRss': false, 'threadCount': 30,
      };
      final zip = android
          ? await source.backupAndroid({...androidBackupSettings(settings, [{}]), 'localProgress': true})
          : await source.backup(portableSettings(settings));
      final dir2 = await root();
      final target = await Library.open(dir2.path, 'zh_CN');
      addTearDown(target.close);
      final copy = await File('${dir2.path}/backups/one/copy.zip').create(recursive: true);
      await File(zip).copy(copy.path);
      const style = {'font': 3, 'fontSlot': 5, 'seconds': 60, 'hideStatusBar': false, 'volume': false};
      final current = {
        'readingStyle': style, 'restoreIgnoreConfig': {for (final key in restorePreferences.keys) key: true},
      };
      final excluded = restoreExclusions(current);
      final result = await target.restore(copy.path, exclude: excluded.toList());
      final raw = result['settings'] as Map;
      final values = restoredSettings(raw, current, excluded, android: android);
      expect((await target.books()).single['name'], '春雨');
      expect(await target.directory('$origin/book'), hasLength(android ? 0 : 1));
      if (android) {
        expect(result['androidLocalPending'], 0);
        expect(raw, isNot(contains('readConfig')));
        expect(raw, isNot(contains('shareReadConfig')));
      }
      expect(await File('${copy.parent.path}/reader-font').exists(), false);
      expect(await File('${copy.parent.path}/dayCover').exists(), false);
      expect(values['readingStyle'], {...style, 'systemFont': 2, 'ttsTimer': 19, 'brightness': 98});
      expect(values['themeConfig'].single['themeName'], '雪');
      expect(values['sort'], 1);
      for (final key in ['layout', 'themeMode', 'night', 'dayPalette', 'showRss', 'threadCount', 'fontSize',
          'dayCover', 'coverShowName']) {
        expect(values, isNot(contains(key)), reason: key);
      }
      final normal = await target.restore(copy.path);
      expect((await target.books()).length, 2);
      final all = restoredSettings(normal['settings'], current, restoreExclusions({}), android: android);
      expect(all['fontSize'], 32);
      expect(all['layout'], 2);
      expect(all['showRss'], false);
      expect(all['readingStyle']['seconds'], 15);
      expect(all['threadCount'], 30);
    });
  }

  testWidgets('原版八项与原 Flutter 索引独立，连续写入排队，失败不丢上次选择', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = <String, dynamic>{'restoreIgnore': [0, 2, -1, 9], 'restoreIgnoreConfig': {'themeMode': true}};
    final write = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      colors: const {'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa},
      library: _Library(), directory: Directory('unused'), settings: settings,
      onSettings: (changes) async {
        calls++;
        if (calls == 1) await write.future;
        if (calls == 2) throw '保存失败';
        settings.addAll(changes);
      },
    )));
    await tester.pumpAndSettle();
    Future<void> open(String label) async {
      await tester.dragUntilVisible(find.text(label), find.byType(ListView).first, const Offset(0, -150));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await open('恢复忽略列表');
    expect(tester.getTopLeft(find.byType(CheckboxListTile).first).dy - tester.getTopLeft(find.byType(RestoreIgnorePanel)).dy, 56);
    List<bool?> checked() => tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).map((c) => c.value).toList();
    expect(checked(), [false, true, false, false, false, false, false, false]);
    await tester.tap(find.text('阅读界面设置'));
    await tester.tap(find.text('线程数'));
    await tester.pump();
    expect(calls, 1);
    write.complete();
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(settings['restoreIgnoreConfig'], {'readConfig': true, 'themeMode': true});
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await open('恢复忽略列表');
    expect(checked(), [true, true, false, false, false, false, false, true]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await open('按数据类型忽略');
    expect(checked().take(3), [true, false, true]);
    await tester.tap(find.text('书架与目录'));
    await tester.pumpAndSettle();
    expect(settings['restoreIgnore'], [2]);
    final excluded = restoreExclusions(settings);
    expect(excluded, containsAll(['book_sources', 'rssSources', 'readConfig', 'themeMode', 'local']));
    expect(excluded.intersection({'books', 'threadCount', 'settings', 'chapters'}), isEmpty);
  });

  testWidgets('toggling restore exclusions changes only the addressed group on each tap', (tester) async {
    final calls = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: RestoreIgnorePanel(
          items: const ['主题', '主题', '本地书籍'],
          initial: const [false, true, false],
          save: (index, value) async {
            calls.add((index, value));
            if (calls.length == 3) throw '保存失败';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getRect(find.byType(CheckboxListTile).first);
    expect(first.top, 54);
    expect(first.height, 48);
    await tester.tap(find.text('主题').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(calls, [(1, false), (2, true)]);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [false, false, true]);
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isTrue);
    await tester.tap(find.text('本地书籍'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsNothing);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isFalse);
  });
}
