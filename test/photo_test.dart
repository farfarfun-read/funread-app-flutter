import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/photo.dart';
import 'cover_fixture.dart';

Future<void> waitForPhoto(WidgetTester tester) async {
  for (var i = 0; i < 100 && find.byType(Image).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(find.byType(Image), findsOneWidget);
}

void main() {
  test('photo settles with the same fit and zoom matrix as the device', () {
    expect(photoLeft(432.84632, 640, 288, 288 / 640, 2.5), closeTo(.8463936, .000001));
    expect(photoLeft(160, 640, 320, .5, 2.5), -240);
  });

  testWidgets('gallery loads only the selected page and respects its bounds', (tester) async {
    final visited = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPhotos(
              context,
              count: 2,
              initial: 1,
              load: (index) async {
                visited.add(index);
                throw const FormatException('missing');
              },
            ),
            child: const Text('预览'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    expect(visited, [1]);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('上一张'));
    await tester.pumpAndSettle();
    expect(visited, [1, 0]);
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('unsupported preview requests a single fallback decode', (tester) async {
    final bytes = Uint8List.fromList('<svg/>'.codeUnits);
    final requests = <String>[];
    final fixture = coverFixture()['image'] as Uint8List;
    late PhotoState selected;
    late Offset point;
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoPanel(
          previewOnTap: true,
          antiAlias: true,
          onHold: (anchor, photo) {
            selected = photo;
            point = anchor;
          },
          load: () async {
            requests.add('image');
            return bytes;
          },
          decode: (value) async {
            requests.add('decode');
            expect(value, bytes);
            return fixture;
          },
        ),
      ),
    );
    await waitForPhoto(tester);
    expect(tester.widget<Image>(find.byType(Image)).isAntiAlias, isTrue);
    expect(requests, ['image', 'decode']);
    await tester.longPressAt(const Offset(50, 60));
    expect(point, const Offset(50, 60));
    expect(await selected.bytes, same(fixture));
    await expectLater(selected.refresh(() async => throw const FormatException('离线')), throwsFormatException);
    expect(await selected.bytes, same(fixture));
    final replacement = Uint8List.fromList(fixture);
    var refreshed = false;
    final done = selected.refresh(() async => replacement).then((_) => refreshed = true);
    for (var i = 0; i < 100 && !refreshed; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(refreshed, isTrue);
    await done;
    await tester.pumpAndSettle();
    expect(await selected.bytes, same(replacement));
    await tester.tapAt(const Offset(80, 80));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(PhotoPanel), findsNWidgets(2));
    expect(tester.widget<PhotoPanel>(find.byType(PhotoPanel).last).antiAlias, isFalse);
    expect(await tester.widget<PhotoPanel>(find.byType(PhotoPanel).last).load(), same(replacement));
    expect(requests, ['image', 'decode']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PhotoPanel), findsOneWidget);
  });

  testWidgets('preview fits source pixels, zooms at the tap, resists overscroll and rotates', (tester) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(640, 240);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      return png!.buffer.asUint8List();
    });
    final photo = GlobalKey<PhotoState>();
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(320, 520);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoPanel(key: photo, load: () async => bytes!),
      ),
    );
    await waitForPhoto(tester);
    await tester.pumpAndSettle();
    final image = find.byType(Image);
    expect(tester.getSize(image), const Size(320, 120));
    expect(tester.getTopLeft(image), const Offset(0, 100));
    expect(tester.getBottomRight(image), const Offset(160, 160));

    final left = await tester.startGesture(const Offset(54.4, 88.4), pointer: 1);
    final right = await tester.startGesture(const Offset(105.6, 171.6), pointer: 2);
    Future<double> pinch(int ms, double span) async {
      final sample = Duration(milliseconds: ms);
      await left.moveTo(const Offset(80, 130) * (1 - span), timeStamp: sample);
      await right.moveTo(const Offset(80, 130) * (1 + span), timeStamp: sample);
      await tester.pump();
      return tester.getBottomRight(image).dx - tester.getTopLeft(image).dx;
    }

    expect(await pinch(60, .64), closeTo(160, .01));
    expect(await pinch(100, .96), closeTo(240, .01));
    expect(await pinch(160, .32), closeTo(80, .01));
    await right.up();
    await left.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(image).dx, closeTo(0, .01));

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
    const expectedOver = -48 + 128 * (280 - 48) / 280;
    expect(over, closeTo(expectedOver / 2, .001));
    await drag.moveBy(const Offset(15, 0));
    await tester.pump();
    const dragged = expectedOver + 30 * (280 - expectedOver) / 280;
    expect(tester.getTopLeft(image).dx, closeTo(dragged / 2, .001));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(image).dx, closeTo((dragged - dragged.truncate()) / 2, .001));
    await zoom();
    expect(tester.getTopLeft(image).dx, closeTo(0, 0.5));

    final touch = await tester.startGesture(const Offset(80, 130));
    photo.currentState!.rotate(50);
    await touch.up();
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(image).dx, closeTo(50, 0.5));
    expect(tester.getBottomRight(image).dy, closeTo(210, 0.5));
  });
}
