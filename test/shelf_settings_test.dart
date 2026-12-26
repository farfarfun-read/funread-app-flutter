import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/shelf_settings.dart';

void main() {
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
