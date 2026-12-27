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
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 56,
            child: QrActions(
              config: const {
                'ink': true,
                'primary': 0xff001122,
                'labels': {'title': 'Scan QR code', 'gallery': 'Gallery'},
              },
              pickImage: () async {
                actions.add('gallery');
                return null;
              },
              finish: (value) => actions.add(value ?? 'back'),
            ),
          ),
        ),
      ),
    );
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
    final picker = Completer<Uint8List?>();
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: QrActions(
          config: const {
            'ink': true,
            'labels': {'title': 'Scan', 'gallery': 'Gallery'},
          },
          pickImage: () {
            actions.add('gallery');
            return picker.future;
          },
          finish: (value) => actions.add(value ?? 'back'),
        ),
      ),
    );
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
