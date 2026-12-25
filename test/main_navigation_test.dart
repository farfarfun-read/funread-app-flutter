import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/main_navigation.dart';

import 'cover_fixture.dart';

void main() {
  testWidgets('navigation keeps stable targets when pages disappear and clears pending counts', (tester) async {
    const channel = MethodChannel('funread/navigation');
    final messenger = tester.binding.defaultBinaryMessenger;
    final taps = <int>[];
    final icons = List.filled(4, coverFixture()['image']);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'labels': {'0': '书架', '1': '发现', '2': '订阅', '3': '我的'},
          'icons': icons, 'active': icons, 'accent': 0xff008800, 'inactive': 0xff777777,
          'eInk': true, 'divider': 0xff333333,
          'state': {'pages': [0, 1, 2, 3], 'selected': 1, 'pending': 9},
        };
      }
      expect(call.method, 'select');
      taps.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: SizedBox(height: 56, child: MainNavigation())));
    await tester.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('发现'));
    await tester.tap(find.bySemanticsLabel('发现'));
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
      const MethodCall('update', {'pages': [0, 2, 3], 'selected': 2, 'pending': 0})), null);
    await tester.pumpAndSettle();
    expect(find.text('9'), findsNothing);
    expect(find.bySemanticsLabel('发现'), findsNothing);
    expect(tester.widget<ImageIcon>(find.byType(ImageIcon).at(1)).color, const Color(0xff008800));
    await tester.tap(find.bySemanticsLabel('订阅'));
    await tester.tap(find.bySemanticsLabel('我的'));
    expect(taps, [1, 1, 2, 3]);
    await tester.pumpWidget(const SizedBox());
  });
}
