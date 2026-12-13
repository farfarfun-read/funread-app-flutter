import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/tap_grid.dart';

void main() {
  testWidgets('tap grid maps the nine physical cells to persisted actions', (tester) async {
    const channel = MethodChannel('funread/tapGrid');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'title': '点击区域', 'close': '关闭'},
          'cells': List.generate(9, (i) => '位置$i'), 'card': 0x99343434,
        };
      }
      actions.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: TapGridScreen()));
    await tester.pumpAndSettle();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    final buttons = find.byType(InkWell);
    expect(tester.getRect(buttons.at(1)), const Rect.fromLTWH(6, 48, 258, 178));
    expect(tester.getRect(buttons.at(9)), const Rect.fromLTWH(535, 416, 259, 178));
    for (var i = 0; i < 9; i++) {
      final position = find.text('位置$i');
      final center = tester.getCenter(position);
      expect(center.dx, closeTo(800 / 3 * (i % 3 + .5), 4));
      expect(center.dy, closeTo(45 + 552 / 3 * (i ~/ 3 + .5), 1));
      await tester.tap(position);
      expect(actions.last.method, 'select');
      expect(actions.last.arguments, i);
    }
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('changed', {'index': 4, 'title': '菜单'})), null);
    await tester.pumpAndSettle();
    expect(find.text('位置4'), findsNothing);
    expect(find.text('菜单'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    expect(actions.last.method, 'close');
  });
}
