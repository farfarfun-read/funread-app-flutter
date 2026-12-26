import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/photo.dart';
import 'cover_fixture.dart';

void main() {
  testWidgets('preview fits source pixels, zooms at the tap, resists overscroll and rotates', (tester) async {
    const channel = MethodChannel('funread/photo');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') return {'labels': {'preview': '预览'}};
      return {'width': 640, 'height': 240, 'bytes': coverFixture()['image']};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(320, 520);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: PhotoPanel()));
    await tester.pumpAndSettle();
    final image = find.byType(Image);
    expect(tester.getSize(image), const Size(320, 120));
    expect(tester.getTopLeft(image), const Offset(0, 100));
    expect(tester.getBottomRight(image), const Offset(160, 160));

    Future<void> zoom() async {
      await tester.tapAt(const Offset(16, 130));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(16, 130));
      await tester.pumpAndSettle();
    }
    await zoom();
    expect(tester.getTopLeft(image), const Offset(-24, 55));
    expect(tester.getBottomRight(image), const Offset(376, 205));
    final drag = await tester.startGesture(const Offset(16, 130));
    await drag.moveTo(const Offset(80, 130));
    await tester.pump();
    final over = tester.getTopLeft(image).dx;
    expect(over, greaterThan(0));
    await drag.moveBy(const Offset(15, 0));
    await tester.pump();
    expect(tester.getTopLeft(image).dx - over, inExclusiveRange(0, 15));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(image).dx, closeTo(0, 0.5));
    await zoom();
    expect(tester.getTopLeft(image).dx, closeTo(0, 0.5));

    final touch = await tester.startGesture(const Offset(80, 130));
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('rotate', 50.0)), null);
    await touch.up();
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(image).dx, closeTo(50, 0.5));
    expect(tester.getBottomRight(image).dy, closeTo(210, 0.5));
  });
}
