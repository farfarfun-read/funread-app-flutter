import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/qr_actions.dart';

void main() {
  test('rejects truncated frame and invalid stride before scanning', () {
    final bytes = Uint8List(90);
    expect(scanCode(bytes, 10, 10, 10, gallery: false), isNull);
    expect(scanCode(bytes, 10, 2, 10, gallery: true), isNull);
    expect(scanCode(bytes, 10, -1, 10, gallery: false), isNull);
  });

  testWidgets('scanner routes gallery cancellation and back without a camera', (tester) async {
    const channel = MethodChannel('funread/qrActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'ink': true, 'primary': 0xff001122,
          'labels': {'title': 'Scan QR code', 'gallery': 'Gallery'}};
      }
      actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 56, child: QrActions()))));
    await tester.pumpAndSettle();
    final title = find.text('Scan QR code');
    expect(tester.getTopLeft(title).dx - tester.getTopLeft(find.byType(QrActions)).dx, 72);
    expect(tester.widget<BackButton>(find.byType(BackButton)).color, Colors.black54);
    expect(tester.widget<Text>(title).style!.fontWeight, FontWeight.w600);
    await tester.tap(find.text('GALLERY'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(actions, ['gallery', 'back']);
  });

  testWidgets('back during gallery selection completes the scanner exactly once', (tester) async {
    const channel = MethodChannel('funread/qrActions');
    final messenger = tester.binding.defaultBinaryMessenger;
    final picker = Completer<Uint8List?>();
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'ink': true, 'labels': {'title': 'Scan', 'gallery': 'Gallery'}};
      }
      actions.add(call.method);
      return call.method == 'gallery' ? picker.future : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: QrActions()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GALLERY'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    picker.complete(Uint8List(8));
    await tester.pumpAndSettle();
    expect(actions, ['gallery', 'back']);
  });
}
