import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/aloud_config.dart';
import 'package:funread_app_flutter/reader_theme.dart' show ReaderSwitch;

void main() {
  testWidgets('system voices cannot be edited and duplicate HTTP names use distinct ids', (tester) async {
    const channel = MethodChannel('funread/speakEngines');
    const id = '4611686018427387904';
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final delayed = Completer<void>();
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'accent': 0xff006622, 'text': 0xff222222,
          'primary': 0xff000000, 'secondary': 0xff777777,
          'toolbar': {
            'title': '朗读引擎', 'action': {'id': 4, 'title': '新增'}, 'icon': pixel, 'more': '更多',
            'items': [{'id': 8, 'title': '本地导入'}, {'id': 10, 'title': '导出'}],
          },
          'labels': {'edit': 'Edit', 'delete': 'Delete', 'book': '书籍', 'general': '通用', 'cancel': '取消'},
          'edit': pixel, 'delete': pixel,
          'items': [
            {'id': 'sys:', 'title': '系统默认', 'checked': calls.isEmpty},
            {'id': '-8', 'version': '3', 'title': 'Voice', 'checked': false},
            {'id': id, 'version': '7', 'title': 'Voice', 'checked': calls.isNotEmpty},
          ],
        };
      }
      calls.add(call);
      if (calls.length == 1 && call.method == 'select') {
        await delayed.future;
        throw PlatformException(code: 'stale');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: AloudConfigPanel.engines()));
    for (var i = 0; i < 100 && find.byTooltip('Edit').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    final icons = find.descendant(of: find.byType(ImageIcon), matching: find.byType(RawImage));
    expect(icons, findsNWidgets(5));
    expect(tester.widgetList<RawImage>(icons).every((icon) => icon.image != null), isTrue);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit'), findsNWidgets(2));
    expect(find.byTooltip('Delete'), findsNWidgets(2));
    final group = find.byType(RadioGroup<String>);
    expect(tester.widget<RadioGroup<String>>(group).groupValue, 'sys:');
    await tester.tap(find.text('Voice').last);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('changed')), null);
    await tester.pumpAndSettle();
    delayed.complete();
    await tester.pumpAndSettle();
    expect(find.text('stale'), findsNothing);
    expect(tester.widget<RadioGroup<String>>(group).groupValue, id);
    await tester.tap(find.byTooltip('Edit').last);
    await tester.tap(find.byTooltip('Delete').first);
    await tester.tap(find.text('系统默认'));
    expect(calls.map((call) => call.method), ['select', 'edit', 'delete', 'select']);
    expect(calls.map((call) => call.arguments), [
      {'id': id, 'version': '7'},
      {'id': id, 'version': '7'},
      {'id': '-8', 'version': '3'},
      'sys:',
    ]);
    calls.clear();
    await tester.tap(find.byTooltip('新增'));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('本地导入'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('dismissPicker')), null);
    await tester.pumpAndSettle();
    expect(find.text('本地导入'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();
    for (final label in ['书籍', '通用', '取消']) {
      await tester.tap(find.text(label));
    }
    expect(calls.map((call) => call.method), ['item', 'menu', 'menu', 'menu', 'menu', 'item', 'book', 'general', 'cancel']);
    expect(calls.take(6).map((call) => call.arguments), [4, true, false, true, false, 10]);
  });

  testWidgets('audio focus gates pause on call and host refresh preserves switches', (tester) async {
    const channel = MethodChannel('funread/aloudConfig');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var ignore = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'accent': 0xff006622, 'text': 0xff222222, 'summary': 0xff333333,
          'labels': {'title': '朗读设置'},
          'night': false,
          'items': [
            {'key': 'ignoreAudioFocus', 'title': '忽略焦点', 'summary': '焦点', 'value': ignore},
            {'key': 'pauseReadAloudWhilePhoneCalls', 'title': '来电暂停', 'summary': '电话', 'value': true, 'enabled': ignore},
            {'key': 'appTtsEngine', 'title': '引擎', 'summary': '系统'},
            {'key': 'sysTtsConfig', 'title': '系统设置', 'summary': ''},
          ],
        };
      }
      if (call.method != 'height') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: AloudConfigPanel()));
    await tester.pumpAndSettle();
    final pause = find.byType(Switch).last;
    final toggle = tester.widget<Switch>(pause);
    expect(toggle.onChanged, isNull);
    expect(toggle.thumbColor!.resolve({WidgetState.disabled, WidgetState.selected}), const Color(0xffbdbdbd));
    final palette = SwitchTheme.of(tester.element(pause)).trackColor!;
    expect(palette.resolve({}), const Color(0x43000000));
    expect(palette.resolve({WidgetState.selected}), const Color(0x80006622));
    expect(toggle.trackColor!.resolve({}), Colors.transparent);
    final track = find.descendant(of: find.byType(ReaderSwitch).last, matching: find.byType(AnimatedContainer));
    Color? trackColor() => (tester.widget<AnimatedContainer>(track).decoration as BoxDecoration).color;
    expect(tester.getSize(pause), const Size(46, 43));
    expect(tester.getSize(track), const Size(22, 14));
    expect(tester.getCenter(track), tester.getCenter(pause));
    expect(trackColor(), const Color(0x1f000000));
    expect(tester.widget<Scrollbar>(find.byType(Scrollbar)).thickness, 4);
    expect(find.text(''), findsNothing);
    expect(tester.getSize(find.text('来电暂停')).height, 22);
    expect(tester.getTopLeft(find.text('来电暂停')).dy - tester.getTopLeft(find.text('忽略焦点')).dy, 67);
    expect(find.ancestor(of: find.text('来电暂停'), matching: find.byType(Opacity)), findsNothing);
    await tester.tap(find.text('来电暂停'));
    expect(calls, isEmpty);
    await tester.tap(find.text('忽略焦点'));
    expect(calls.single.arguments, {'key': 'ignoreAudioFocus', 'value': true});
    ignore = true;
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('changed')), null);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(pause).onChanged, isNotNull);
    expect(tester.widget<Switch>(pause).value, isTrue);
    expect(trackColor(), const Color(0x80006622));
    await tester.tap(pause);
    expect(calls.last.arguments, {'key': 'pauseReadAloudWhilePhoneCalls', 'value': false});
    await tester.tap(find.text('引擎'));
    await tester.tap(find.text('系统设置'));
    expect(calls.map((call) => call.method), ['set', 'set', 'appTtsEngine', 'sysTtsConfig']);
  });
}
