import 'dart:convert';

import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/about.dart';

void main() {
  testWidgets('release notes render Markdown, resize and dispatch both downloads', (tester) async {
    final actions = <String>[];
    final config = {
      'primary': 0xff333333,
      'accent': 0xff223344,
      'background': 0xffffffff,
      'text': 0xff111111,
      'content': '## CI release\n\n**Offline** 雪😀',
      'secondary': 0xff333333,
      'divider': 0xffbbbbbb,
      'pill': 0x10000000,
      'title': 'v1.3.2',
      'labels': {'download': 'Download', 'page': 'Release Page', 'now': 'Download'},
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 256,
            height: 235,
            child: UpdatePanel(
              config: config,
              link: (_) async {},
              resize: (v) => expect(v, inInclusiveRange(143, 475)),
              open: (download) => actions.add(download ? 'download' : 'page'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('CI release', findRichText: true), findsWidgets);
    expect(find.textContaining('Offline', findRichText: true), findsWidgets);
    expect(find.textContaining('**Offline**', findRichText: true), findsNothing);
    final panel = tester.getRect(find.byType(UpdatePanel));
    expect(tester.getRect(find.byType(AppBar)).bottom, panel.top + 56);
    expect(tester.getCenter(find.text('Release Page')).dy, closeTo(panel.bottom - 30, 1));
    expect(tester.getCenter(find.text('Download')).dy, closeTo(panel.bottom - 30, 1));
    expect(
      find.byWidgetPredicate((widget) => widget is Material && widget.color?.toARGB32() == 0x10223344),
      findsOneWidget,
    );
    for (final label in ['DOWNLOAD', 'Release Page', 'Download']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(actions, ['download', 'page', 'download']);
  });

  testWidgets('about preserves version, launches the selected actions and disables repeat checks', (tester) async {
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final calls = <String>[];
    final config = {
      'primary': 0xff333333,
      'accent': 0xff223344,
      'background': 0xffffffff,
      'text': 0xff111111,
      'secondary': 0xff777777,
      'summary': 0xff555555,
      'card': 0xfff0f0f0,
      'pill': 0x11000000,
      'menuColor': 0xff112233,
      'version': 'V1.3.1',
      'checking': false,
      'icon': pixel,
      'share': pixel,
      'scoring': pixel,
      'update': pixel,
      'labels': {
        'name': 'FunRead',
        'description': 'Read in FunRead',
        'title': 'About',
        'license': 'GPL-3.0',
        'share': 'Share',
        'scoring': 'Rate',
        'check_update': 'Check updates',
        'checking': 'Checking for updates',
        'update_log': "What's new",
      },
      'rows': [
        {'title': 'Project'},
        {'key': 'project_home', 'title': 'Home', 'description': 'Project page'},
        {'key': 'privacyPolicy', 'title': 'Privacy'},
      ],
    };
    final done = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 540,
            child: AboutScreen(
              config: config,
              invoke: (action) async {
                calls.add(action);
                if (action == 'check_update') await done.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('V1.3.1'), findsOneWidget);
    expect(tester.widget<AppBar>(find.byType(AppBar)).actionsIconTheme?.color, const Color(0xff112233));
    final log = find.text("What's new");
    expect(tester.getSize(find.ancestor(of: log, matching: find.byType(InkWell)).first).height, 44);
    expect(tester.getSize(log).width, greaterThanOrEqualTo(25));
    await tester.tap(find.byTooltip('Share'));
    await tester.tap(find.byTooltip('Rate'));
    await tester.tap(find.text('Check updates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checking for updates'));
    await tester.tap(log);
    await tester.drag(find.byType(ListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Project page'));
    await tester.tap(find.text('Privacy'));
    done.complete();
    await tester.pump();
    expect(calls, ['share', 'scoring', 'check_update', 'update_log', 'project_home', 'privacyPolicy']);

    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: AboutScreen(
      config: {...config, 'icon': null, 'version': 'v0.0.3'}, invoke: (_) async {},
    )));
    await tester.pumpAndSettle();
    final icon = find.ancestor(of: find.image(const AssetImage('assets/image_funread.png')), matching: find.byType(ClipOval));
    expect(tester.getRect(icon), const Rect.fromLTWH(126, 92, 68, 68));
    expect(find.text('v0.0.3'), findsOneWidget);
    final description = tester.widget<Text>(find.byWidgetPredicate(
        (w) => w is Text && w.textSpan?.toPlainText() == 'Read in FunRead'));
    expect(description.style!.height! * description.style!.fontSize!, 26);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无匹配 APK 时仅可手动前往发布页，离线日志随应用提供', (tester) async {
    final calls = <bool>[];
    await tester.pumpWidget(MaterialApp(home: UpdatePanel(
      config: const {
        'primary': 0xff2435c8, 'accent': 0xff105ffa, 'background': 0xfff6f7fb, 'text': 0xff212121,
        'divider': 0xffe3e3e3, 'secondary': 0xa6000000, 'pill': 0x10000000, 'title': 'hourly-1848',
        'content': '', 'labels': {'page': '前往发布页', 'download': '下载'},
      },
      open: calls.add,
      link: (_) async {},
    )));
    await tester.pumpAndSettle();
    expect(find.text('下载'), findsNothing);
    await tester.tap(find.text('前往发布页'));
    expect(calls, [false]);
    final bundle = DefaultAssetBundle.of(tester.element(find.byType(UpdatePanel)));
    expect(await bundle.loadString('android/app/src/main/assets/updateLog.md'), contains('# 更新日志'));
  });
}
