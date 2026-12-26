import 'dart:typed_data' show Float64List;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/photo.dart';
import 'cover_fixture.dart';

void main() {
  testWidgets('preview renders unscaled source pixels and follows zoom and rotation', (tester) async {
    const channel = MethodChannel('funread/photo');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') return {'background': 0xffffffff, 'labels': {'preview': '预览'}};
      return {'width': 640, 'height': 240, 'bytes': coverFixture()['image']};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: PhotoPanel()));
    Future<void> move(List<double> matrix) async {
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('matrix', Float64List.fromList(matrix))), null);
      await tester.pumpAndSettle();
    }

    await move([0.5, 0, 0, 0, 0.5, 200]);
    final image = find.byType(Image);
    expect(tester.getSize(image), const Size(320, 120));
    expect(tester.getTopLeft(image), const Offset(0, 100));
    expect(tester.getBottomRight(image), const Offset(160, 160));
    await move([1.25, 0, -40, 0, 1.25, 0]);
    expect(tester.getBottomRight(image), const Offset(380, 150));
    await move([0, -0.5, 320, 0.5, 0, 0]);
    expect(tester.getBottomRight(image), const Offset(100, 160));
  });
}
