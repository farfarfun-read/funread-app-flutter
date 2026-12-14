import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/qr_actions.dart';

void main() {
  testWidgets('scanner leaves camera preview to Android and routes gallery and back', (tester) async {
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
    expect(find.text('Scan QR code'), findsOneWidget);
    await tester.tap(find.text('GALLERY'));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(actions, ['gallery', 'back']);
  });
}
