import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/explore.dart';
import 'package:funread_app_flutter/sources.dart';

void main() {
  testWidgets('discovery expands one source and dispatches categories and login to it', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff008844, 'accent': 0xff006622, 'background': 0xffffffff,
          'text': 0xff333333, 'secondary': 0xff666666,
          'labels': {
            'title': '发现', 'empty': '空', 'group': '分组', 'edit': '编辑', 'top': '置顶',
            'login': '登录', 'search': '搜索', 'refresh': '刷新', 'delete': '删除',
          },
        };
      }
      calls.add(call);
      if (call.method == 'kinds') {
        return [
          {'title': '说明', 'url': null},
          {'title': '热门', 'url': '/popular', 'grow': 1.0},
          {'title': '最新', 'url': '/latest', 'wrap': true, 'basis': 0.5},
        ];
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(exploreChannel, null));
    Future<void> send(MethodCall call) async {
      await messenger.handlePlatformMessage(
        exploreChannel.name, exploreChannel.codec.encodeMethodCall(call), null,
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MaterialApp(home: SourcesScreen(explore: true)));
    await tester.pumpAndSettle();
    await send(const MethodCall('update', {
      'groups': [],
      'items': [
        {'key': 'a', 'name': '甲', 'login': false},
        {'key': 'b', 'name': '乙', 'login': true},
      ],
    }));
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    expect(calls.single.arguments, 'a');
    expect(tester.getCenter(find.text('最新')).dy, greaterThan(tester.getCenter(find.text('热门')).dy));
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(find.text('说明'), findsOneWidget);
    await tester.tap(find.text('说明'));
    expect(calls.last.method, 'kinds');
    await tester.tap(find.text('热门'));
    expect(calls.last.arguments, {'key': 'b', 'title': '热门', 'url': '/popular'});
    await send(const MethodCall('compress'));
    expect(find.text('最新'), findsNothing);
    await tester.longPress(find.text('乙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'login');
    expect(calls.last.arguments, 'b');
    await tester.longPress(find.text('甲'));
    await tester.pumpAndSettle();
    expect(find.text('登录'), findsNothing);
  });
}
