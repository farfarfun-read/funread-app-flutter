import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/group_edit.dart';

void main() {
  for (final canDelete in [true, false]) {
    testWidgets('group editor retains the draft after a cover change (delete=$canDelete)', (tester) async {
      const channel = MethodChannel('funread/groupEdit');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      var previews = 0;
      final save = Completer<bool>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'preview') {
          previews++;
          return base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
        }
        if (call.method == 'config') {
          return {
            'labels': {'title': '分组编辑', 'name': '名称', 'sort': '排序', 'refresh': '允许下拉刷新',
              'delete': '删除', 'cancel': '取消', 'ok': '确定', 'cover': '封面'},
            'sorts': ['默认', '阅读时间', '更新时间'], 'sort': -1, 'canDelete': canDelete,
            'cover': '', 'name': '雪', 'refresh': true, 'primary': 0xff001122, 'card': 0xffffffff,
            'accent': 0xff006622, 'text': 0xff333333, 'background': 0xffffffff,
          };
        }
        calls.add(call);
        if (call.method == 'save') {
          if (call.arguments['name'] == '') return false;
          return save.isCompleted ? true : await save.future;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(const MaterialApp(home: GroupEditPanel()));
      await tester.pumpAndSettle();
      expect(find.text('删除'), canDelete ? findsOneWidget : findsNothing);
      if (!canDelete) {
        await tester.tap(find.text('取消'));
        expect(calls.single.method, 'cancel');
        return;
      }
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments, {'name': '', 'sort': -1, 'refresh': true});
      await tester.enterText(find.byType(TextField), '雪😀');
      await tester.tap(find.text('允许下拉刷新'));
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('更新时间').last);
      await tester.pumpAndSettle();
      expect(previews, 1);
      await tester.tap(find.byType(Image));
      expect(calls.last.method, 'cover');
      Future<void> loading(bool value) async {
        await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('coverLoading', value)), null);
        await tester.pump();
      }
      await loading(true);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('确定'));
      expect(calls.last.method, 'cover');
      await loading(false);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('雪😀'), findsOneWidget);
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('cover', 'local.jpg')), null);
      await tester.pumpAndSettle();
      expect(previews, 2);
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(calls.last.arguments, {'name': '雪😀', 'sort': 1, 'refresh': false});
      expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
      await tester.tap(find.text('允许下拉刷新'));
      await tester.tap(find.text('确定'));
      expect(calls.where((c) => c.method == 'save'), hasLength(2));
      save.complete(false);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
      await tester.tap(find.text('确定'));
      expect(calls.where((c) => c.method == 'save'), hasLength(3));
      expect(calls.last.arguments, {'name': '雪😀', 'sort': 1, 'refresh': false});
    });
  }
}
