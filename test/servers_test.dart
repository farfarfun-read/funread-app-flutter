import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/servers.dart';

import 'store.dart';

void main() {
  testWidgets('server actions use stable IDs after reorder and require confirmation', (tester) async {
    const channel = MethodChannel('funread/servers');
    final messenger = tester.binding.defaultBinaryMessenger;
    const id = 4611686018427387906;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'selected': -1, 'background': 0xffffffff, 'text': 0xff111111, 'primary': 0xff112233,
          'secondary': 0xff555555, 'accent': 0xff0055aa, 'divider': 0xffaaaaaa,
          'add': pixel, 'edit': pixel, 'delete': pixel,
          'labels': {for (final key in ['add', 'title', 'edit', 'delete', 'prompt', 'confirm', 'yes', 'no',
            'default', 'cancel', 'ok']) key: key},
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ServersPanel()));
    await tester.pumpAndSettle();
    var revision = 0;
    Future<void> rows(List<int> ids) async {
      final store = testStore('servers', [
        for (final (i, key) in ids.indexed) [key, 'Duplicate', 'WEBDAV', 'private', i],
      ]);
      final items = storedRows((store, 'servers'));
      expect(items, [for (final key in ids) {'id': key, 'name': 'Duplicate'}]);
      var done = false;
      unawaited(messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall(
        'rows', {'revision': ++revision, 'store': store})), (_) => done = true));
      for (var i = 0; i < 100 && !done; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(done, isTrue);
      await tester.pumpAndSettle();
    }
    await rows([id, id + 1]);
    await tester.tap(find.text('Duplicate').first);
    await rows([id + 1, id]);
    await tester.tap(find.byTooltip('edit').last);
    expect(calls.last.arguments, {'id': id, 'revision': 2});
    await tester.tap(find.byTooltip('delete').first);
    await tester.pumpAndSettle();
    await rows([id + 1, id]);
    await tester.tap(find.text('yes'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'edit');
    for (final answer in ['no', 'yes']) {
      await tester.tap(find.byTooltip('delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
      expect(calls.last.method, answer == 'yes' ? 'delete' : 'edit');
    }
    expect(calls.last.arguments, {'id': id + 1, 'revision': 3});
    await tester.tap(find.text('ok'));
    expect(calls.last.arguments, {'id': id, 'revision': 3});
    await rows([id + 1]);
    await tester.tap(find.text('ok'));
    expect(calls.last.arguments, {'id': -1, 'revision': 4});
    await tester.tap(find.byTooltip('add'));
    await tester.tap(find.text('cancel'));
    await tester.tap(find.text('default'));
    expect(calls.map((c) => c.method), ['ready', 'edit', 'delete', 'ok', 'ok', 'add', 'cancel', 'default']);
  });
}
