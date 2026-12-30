import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/explore.dart';
import 'package:funread_app_flutter/sources.dart';

import 'store.dart';

void main() {
  for (final night in [false, true]) {
    testWidgets('发现分类保留行距、圆角和展开位置，过期请求不能覆盖另一书源 night=$night', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 240);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final old = Completer<List<Map>>();
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: night ? Brightness.dark : Brightness.light),
        home: Scaffold(body: ExploreList(
          items: [for (var i = 0; i < 12; i++) {'name': '书源$i', 'key': '$i'}],
          load: (item) async => item['key'] == '0' ? await old.future :
              [{'title': '热门', 'url': '/hot'}, {'title': '说明', 'url': null}],
          open: (item, title, url) async => opened.add("${item['key']}:$url"),
          onMenu: (_, _) {}, empty: '空', eInk: false,
          text: night ? Colors.white : Colors.black, secondary: Colors.grey, accent: Colors.blue,
        )),
      ));
      Finder material(String title) => find.ancestor(of: find.text(title), matching: find.byType(Material)).first;
      expect(tester.getRect(material('书源0')), const Rect.fromLTWH(16, 12, 288, 34));
      expect(tester.widget<Material>(material('书源0')).color, Color(night ? 0x10ffffff : 0x10000000));
      await tester.tap(find.text('书源0'));
      await tester.pump();
      await tester.tap(find.text('书源2'));
      await tester.pumpAndSettle();
      old.complete([{'title': '旧结果', 'url': '/old'}]);
      await tester.pumpAndSettle();
      expect(find.text('旧结果'), findsNothing);
      expect(tester.getTopLeft(material('书源2')).dy, 12);
      final button = material('热门');
      expect(tester.getTopLeft(button), const Offset(30, 60));
      expect(tester.widget<Material>(button).borderRadius, BorderRadius.circular(16));
      expect(tester.widget<Material>(button).color, Color(night ? 0x634d4d4d : 0x63acacac));
      await tester.tap(find.text('说明'));
      await tester.tap(find.text('热门'));
      expect(opened, ['2:/hot']);
    });
  }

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
    final store = testStore('book_sources', [
      for (final (i, key) in ['a','b'].indexed)
        [key, i == 0 ? '甲' : '乙', null, 0, null, i, true, true, null, null, null, null,
          if (i == 1) '/login' else null, ...List.filled(5, null), 42, 0, 0, '/explore', ...List.filled(8, null)],
    ]);
    await send(MethodCall('update', {'store': store, 'revision': 3}));
    await waitForRows(tester, '乙', 1);
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    expect(calls.single.arguments, {'key': 'a', 'revision': 3});
    expect(tester.getCenter(find.text('最新')).dy, greaterThan(tester.getCenter(find.text('热门')).dy));
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(find.text('说明'), findsOneWidget);
    await tester.tap(find.text('说明'));
    expect(calls.last.method, 'kinds');
    await tester.tap(find.text('热门'));
    expect(calls.last.arguments, {'key': 'b', 'revision': 3, 'title': '热门', 'url': '/popular'});
    await send(const MethodCall('compress'));
    expect(find.text('最新'), findsNothing);
    await tester.longPress(find.text('乙'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PopupMenuItem<String>).first).width, 196);
    expect(tester.getTopLeft(find.byType(PopupMenuItem<String>).first).dx, 16);
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'login');
    expect(calls.last.arguments, {'key': 'b', 'revision': 3});
    await tester.longPress(find.text('甲'));
    await tester.pumpAndSettle();
    expect(find.text('登录'), findsNothing);
  });
}
