import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/welcome.dart';

import 'cover_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Directory> root() async {
    final data = await Directory.systemTemp.createTemp('fr-artwork-');
    addTearDown(() => data.delete(recursive: true));
    return data;
  }

  test('升级只搬运本机 covers 下的日夜封面和欢迎图，不把路径带进设置或外来备份', () async {
    final data = await root();
    final files = await Directory('${data.path}/files').create();
    final external = await Directory('${data.path}/external').create();
    final original = coverFixture()['image'] as List<int>;
    Future<File> save(Directory dir, String hash) async {
      final file = File('${dir.path}/covers/${hash * 32}.PNG');
      await file.create(recursive: true);
      return file.writeAsBytes(original);
    }
    final day = await save(external, 'a'), night = await save(files, 'b');
    final xml = '''<map>
      <string name="welcomeImagePath">${day.path}</string>
      <string name="welcomeImagePathDark">${night.path}</string>
      <string name="defaultCover">${night.path}</string>
      <string name="defaultCoverDark">${day.path}</string>
      <boolean name="customWelcome" value="true"/>
      <boolean name="welcomeShowIconDark" value="false"/>
    </map>''';
    final paths = <String, String>{};
    androidPreferences(xml, artwork: paths);
    expect(paths, isEmpty);
    final prefs = androidPreferences(xml, local: true, artwork: paths);
    expect(prefs['customWelcome'], true);
    expect(prefs['nightLogo'], false);
    expect(jsonEncode(prefs), isNot(contains(data.path)));
    expect(await migrateLegacyArtwork(files, external, paths), {'dayCover': true, 'nightCover': true});
    for (final slot in ['files/welcome-day', 'files/welcome-night', 'databases/dayCover', 'databases/nightCover']) {
      expect(await File('${data.path}/$slot').readAsBytes(), original);
    }
    final target = File('${files.path}/welcome-day');
    await target.writeAsString('已有图片');
    await migrateLegacyArtwork(files, external, paths);
    expect(await target.readAsString(), '已有图片');
    expect(await day.readAsBytes(), original);
    expect(await night.readAsBytes(), original);
  });

  test('受损图片、链接、越界及 URI 不进入欢迎图，仍保留有效封面', () async {
    final data = await root();
    final files = await Directory('${data.path}/files').create();
    final dir = await Directory('${files.path}/covers').create();
    final image = await File('${dir.path}/${'a' * 32}.jpg').writeAsBytes(coverFixture()['image'] as List<int>);
    final link = await Link('${dir.path}/${'b' * 32}.jpg').create(image.path);
    final damaged = await File('${dir.path}/${'c' * 32}.jpg').writeAsString('无效数据');
    final other = await Directory('${data.path}/other').create();
    await Link('${other.path}/covers').create(dir.path);
    final external = await Directory('${data.path}/external').create();
    await Directory('${external.path}/covers').create();
    final foreign = await Link('${external.path}/covers/${'a' * 32}.jpg').create(image.path);
    expect(await migrateLegacyArtwork(files, external, {'nightCover': foreign.path}), isEmpty);
    expect(await File('${data.path}/databases/nightCover').exists(), isFalse);
    for (final path in [link.path, image.uri.toString(), '${dir.path}/../covers/${'a' * 32}.jpg',
        '${other.path}/covers/${'a' * 32}.jpg']) {
      expect(await migrateLegacyArtwork(files, other, {'welcome-day': path}), isEmpty);
      expect(await File('${files.path}/welcome-day').exists(), isFalse);
    }
    expect(await migrateLegacyArtwork(files, null, {
      'welcome-day': damaged.path, 'dayCover': image.path,
    }), {'dayCover': true});
    expect(await File('${files.path}/welcome-day').exists(), isFalse);
    expect(await File('${files.path}/welcome-day.tmp').exists(), isFalse);
  });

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
