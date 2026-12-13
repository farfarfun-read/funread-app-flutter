import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/aloud_config.dart';

void main() {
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
          'items': [
            {'key': 'ignoreAudioFocus', 'title': '忽略焦点', 'summary': '焦点', 'value': ignore},
            {'key': 'pauseReadAloudWhilePhoneCalls', 'title': '来电暂停', 'summary': '电话', 'value': true},
            {'key': 'appTtsEngine', 'title': '引擎', 'summary': '系统'},
            {'key': 'sysTtsConfig', 'title': '系统设置', 'summary': '设置'},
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
    expect(tester.widget<Switch>(pause).onChanged, isNull);
    expect(tester.getSize(find.text('来电暂停')).height, 22);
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
    await tester.tap(pause);
    expect(calls.last.arguments, {'key': 'pauseReadAloudWhilePhoneCalls', 'value': false});
    await tester.tap(find.text('引擎'));
    await tester.tap(find.text('系统设置'));
    expect(calls.map((call) => call.method), ['set', 'set', 'appTtsEngine', 'sysTtsConfig']);
  });
}
