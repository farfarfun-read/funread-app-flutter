import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/android_components.dart';
import 'package:xml/xml.dart';

class _Components extends AndroidComponents {
  final state = {for (final alias in ReaderAlias.values) alias: alias.defaultEnabled};
  final writes = <(ReaderAlias, bool)>[];
  (ReaderAlias, bool)? fail;

  @override
  bool enabled(ReaderAlias alias) => state[alias]!;

  @override
  void setEnabled(ReaderAlias alias, bool enable) {
    writes.add((alias, enable));
    if (fail == (alias, enable)) throw const FormatException('failed');
    state[alias] = enable;
    expect(enabled(ReaderAlias.defaultIcon) || enabled(ReaderAlias.lightIcon), isTrue);
  }
}

void main() {
  const primary = ReaderAlias.defaultIcon, light = ReaderAlias.lightIcon, process = ReaderAlias.processText;

  test('文字处理和启动图标别名指向同一个 Activity，普通分享与打开文件保留在主入口', () {
    final xml = XmlDocument.parse(File('android/app/src/main/AndroidManifest.xml').readAsStringSync());
    final app = xml.findAllElements('application').single;
    const activityName = 'com.ryanheise.audioservice.AudioServiceActivity';
    final main = app.findElements('activity').singleWhere((a) => a.getAttribute('android:name') == activityName);
    final aliases = app.findElements('activity-alias').toList();
    List<String> values(XmlElement entry, String tag) =>
        [for (final child in entry.findAllElements(tag)) child.getAttribute('android:name')!];
    expect(values(main, 'action'), containsAll(['android.intent.action.VIEW', 'android.intent.action.SEND']));
    expect(values(main, 'action'), isNot(contains('android.intent.action.PROCESS_TEXT')));
    for (final alias in ReaderAlias.values) {
      final element = aliases.singleWhere((a) => a.getAttribute('android:name') == '.${alias.name}');
      expect(element.getAttribute('android:targetActivity'), activityName);
      expect(element.getAttribute('android:enabled') != 'false', alias.defaultEnabled);
      expect(element.getAttribute('android:exported'), 'true');
      if (alias == process) {
        expect(values(element, 'action'), ['android.intent.action.PROCESS_TEXT']);
        expect(values(element, 'category'), ['android.intent.category.DEFAULT']);
        expect(element.findAllElements('data').single.getAttribute('android:mimeType'), 'text/plain');
      } else {
        expect(values(element, 'action'), ['android.intent.action.MAIN']);
        expect(values(element, 'category'), ['android.intent.category.LAUNCHER']);
      }
    }
  });

  test('切换图标先启后禁，保留系统选中文字搜索开关', () {
    for (final enabled in [true, false]) {
      final components = _Components()..state[process] = enabled;
      components.selectIcon(true);
      expect(components.state, {primary: false, light: true, process: enabled});
      components.selectIcon(false);
      expect(components.state, {primary: true, light: false, process: enabled});
      expect(components.writes, [(light, true), (primary, false), (primary, true), (light, false)]);
    }
  });

  test('启用新图标或禁用旧图标失败时保留原入口', () {
    for (final failure in [(light, true), (primary, false)]) {
      final components = _Components()..fail = failure;
      expect(() => components.selectIcon(true), throwsFormatException);
      expect(components.state, {primary: true, light: false, process: true});
    }
  });
}
