import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/welcome.dart';

void main() {
  testWidgets('welcome retains reserved space when the custom image hides the logo or text', (tester) async {
    var name = '趣读';
    var text = true;
    var logo = true;
    Future<void> launch() async {
      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeScreen(
            key: UniqueKey(),
            title: name,
            accent: const Color(0xff336699),
            showIcon: logo,
            showText: text,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Asset decoding completes outside the widget test clock.
      for (var i = 0; i < 100 && logo && tester.widget<RawImage>(find.byType(RawImage)).image == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      if (logo) expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    }

    await launch();
    final title = find.text('趣读');
    final top = tester.getTopLeft(title);
    expect(tester.widget<Text>(title).style!.color, const Color(0xff336699));
    expect(tester.getSize(find.byType(Image)), const Size.square(96));
    final position = tester.getCenter(find.byType(Image));
    expect(find.text('书香随行'), findsOneWidget);
    logo = false;
    await launch();
    expect(find.byType(Image), findsNothing);
    expect(tester.getTopLeft(title), top);
    text = false;
    logo = true;
    await launch();
    expect(title, findsNothing);
    final slogan = find.text('farfarfun · FunRead', skipOffstage: false);
    expect(
      tester.widget<Visibility>(find.ancestor(of: slogan, matching: find.byType(Visibility))).visible,
      isFalse,
    );
    expect(tester.getCenter(find.byType(Image)), position);

    text = true;
    name = 'FunRead';
    await tester.binding.setSurfaceSize(const Size(340, 144));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await launch();
    expect(tester.getBottomLeft(find.text(name)).dy, lessThanOrEqualTo(tester.getTopLeft(find.byType(Image)).dy));
    expect(tester.takeException(), isNull);
  });
}
