import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf_settings.dart';

void main() {
  testWidgets('320dp 书架布局按原版等分视图和排序，放大系统字体后可滚动选择并确认', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final values = Int32List(7);
    Int32List? saved;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!,
      ),
      home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () async {
        saved = await showDialog<Int32List>(context: context, builder: (_) => ShelfSettingsPanel(config: {
          'background': 0xffffffff, 'card': 0xffffffff, 'text': 0xff000000,
          'accent': 0xff112233, 'primary': 0xff112233,
          'values': values, 'groups': ['标签', '文件夹'],
          'layouts': ['列表', '网格三列', '网格四列', '网格五列', '网格六列'],
          'sorts': ['按阅读时间', '按更新时间', '按书名', '手动排序', '综合排序', '按作者'],
          'switches': ['显示未读标志', '显示上次更新时间', '显示等待更新数量', '显示快速滚动条'],
          'labels': {'title': '书架布局', 'group': '分组样式', 'view': '视图', 'sort': '排序',
            'ok': '确定', 'cancel': '取消'},
        }));
      }, child: const Text('设置')))),
    ));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('视图')).dx, 30);
    expect(tester.getTopLeft(find.text('排序')).dx, 166);
    for (final name in ['网格六列', '按作者', '确定']) {
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    expect(saved, [0, 4, 5, 0, 0, 0, 0]);
    expect(values, Int32List(7));
  });

  for (final save in [false, true]) {
    testWidgets('shelf draft save=$save', (tester) async {
      const channel = MethodChannel('funread/shelfSettings');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      // The engine delivers platform replies as read-only bytes.
      const codec = StandardMethodCodec();
      messenger.setMockMessageHandler(channel.name, (message) async {
        final call = codec.decodeMethodCall(message);
        if (call.method == 'config') {
          return codec.encodeSuccessEnvelope({
            'background': 0xffffffff, 'card': 0xffffffff, 'text': 0xff000000,
            'accent': 0xff112233, 'primary': 0xff112233,
            'values': Int32List(7), 'groups': ['Tab', 'Folder'],
            'layouts': ['list', 'grid3', 'grid4', 'grid5', 'grid6'],
            'sorts': ['time', 'latest', 'name', 'manual', 'both', 'author'],
            'switches': ['unread', 'date', 'pending', 'scroll'],
            'labels': {for (final key in ['title', 'group', 'view', 'sort', 'ok', 'cancel']) key: key},
          }).asUnmodifiableView();
        }
        calls.add(call);
        return codec.encodeSuccessEnvelope(null);
      });
      addTearDown(() => messenger.setMockMessageHandler(channel.name, null));
      await tester.pumpWidget(const MaterialApp(home: ShelfSettingsPanel()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tab'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folder').last);
      await tester.pumpAndSettle();
      for (final name in ['unread', 'scroll', 'grid6', 'author']) {
        await tester.ensureVisible(find.text(name));
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      expect(calls, isEmpty);
      await tester.tap(find.text(save ? 'ok' : 'cancel'));
      await tester.pumpAndSettle();
      expect(calls.single.method, save ? 'save' : 'cancel');
      expect(calls.single.arguments, save ? [1, 4, 5, 1, 0, 0, 1] : null);
    });
  }
}
