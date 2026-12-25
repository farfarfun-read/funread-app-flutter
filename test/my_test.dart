import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/my.dart';

void main() {
  testWidgets('My tab uses stored theme values and the actual web service state', (tester) async {
    const channel = MethodChannel('funread/my');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'title': '我的', 'help': '帮助', 'cancel': '取消'},
          'primary': 0xff008844, 'accent': 0xff006622, 'background': 0xffffffff,
          'text': 0xff333333, 'secondary': 0xff666666,
          'service': {'running': false, 'address': ''},
          'choices': ['跟随系统', '墨水屏'], 'values': ['0', '3'], 'theme': '0',
          'rows': [
            {'key': 'themeMode', 'title': '主题模式'},
            {'key': 'webService', 'title': 'Web 服务', 'description': '开启服务'},
            {'key': null, 'title': '其他'},
            {'key': 'bookmark', 'title': '书签'},
          ],
        };
      }
      actions.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: MyScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签'));
    expect(actions.single.method, 'bookmark');
    await tester.tap(find.text('主题模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('墨水屏'));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'themeMode');
    expect(actions.last.arguments, '3');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'webService');
    expect(actions.last.arguments, true);
    expect(tester.widget<Switch>(find.byType(Switch)).value, false);
    const address = 'http://127.0.0.1:1122';
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('service', {'running': true, 'address': address})),
      null,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, true);
    await tester.longPress(find.text(address));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制地址'));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'copy');
    for (final active in [true, false]) {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('service', {'running': active, 'address': ''})),
        null,
      );
      await tester.pumpAndSettle();
      expect(find.text(address), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, active);
      await tester.longPress(find.text('Web 服务'));
      await tester.pumpAndSettle();
      expect(find.text('复制地址'), findsNothing);
    }
  });
}
