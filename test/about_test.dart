import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/about.dart';

void main() {
  testWidgets('release notes render Markdown, resize and dispatch both downloads', (tester) async {
    const channel = MethodChannel('funread/update');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'accent': 0xff223344, 'background': 0xffffffff, 'text': 0xff111111,
          'content': '## CI release\n\n**Offline** 雪😀', 'secondary': 0xff333333,
          'divider': 0xffbbbbbb, 'pill': 0x10000000, 'title': 'v1.3.2',
          'labels': {'download': 'Download', 'page': 'Release Page', 'now': 'Download'},
        };
      }
      if (call.method == 'height') {
        expect(call.arguments, inInclusiveRange(143, 475));
        return null;
      }
      actions.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 256, height: 235, child: UpdatePanel()))));
    await tester.pumpAndSettle();
    expect(find.textContaining('CI release', findRichText: true), findsWidgets);
    expect(find.textContaining('Offline', findRichText: true), findsWidgets);
    expect(find.textContaining('**Offline**', findRichText: true), findsNothing);
    final panel = tester.getRect(find.byType(UpdatePanel));
    expect(tester.getRect(find.byType(AppBar)).bottom, panel.top + 56);
    expect(tester.getCenter(find.text('Release Page')).dy, closeTo(panel.bottom - 30, 1));
    expect(tester.getCenter(find.text('Download')).dy, closeTo(panel.bottom - 30, 1));
    expect(find.byWidgetPredicate((widget) =>
        widget is Material && widget.color?.toARGB32() == 0x10223344), findsOneWidget);
    for (final label in ['DOWNLOAD', 'Release Page', 'Download']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(actions, ['download', 'page', 'download']);
  });

  testWidgets('about preserves version, launches the selected actions and disables repeat checks', (tester) async {
    const channel = MethodChannel('funread/about');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'accent': 0xff223344, 'background': 0xffffffff, 'text': 0xff111111,
          'secondary': 0xff777777, 'summary': 0xff555555, 'card': 0xfff0f0f0, 'pill': 0x11000000,
          'menuColor': 0xff112233, 'version': 'V1.3.1', 'checking': false, 'icon': pixel, 'share': pixel, 'scoring': pixel, 'update': pixel,
          'labels': {
            'name': 'FunRead', 'description': 'Read in FunRead', 'title': 'About', 'license': 'GPL-3.0',
            'share': 'Share', 'scoring': 'Rate', 'check_update': 'Check updates',
            'checking': 'Checking for updates', 'update_log': "What's new",
          },
          'rows': [
            {'title': 'Project'},
            {'key': 'project_home', 'title': 'Home', 'description': 'Project page'},
            {'key': 'privacyPolicy', 'title': 'Privacy'},
          ],
        };
      }
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 320, height: 540, child: AboutScreen()))));
    await tester.pumpAndSettle();
    expect(find.text('V1.3.1'), findsOneWidget);
    expect(tester.widget<AppBar>(find.byType(AppBar)).actionsIconTheme?.color, const Color(0xff112233));
    final log = find.text("What's new");
    expect(tester.getSize(find.ancestor(of: log, matching: find.byType(InkWell)).first).height, 44);
    expect(tester.getSize(log).width, greaterThanOrEqualTo(25));
    await tester.tap(find.byTooltip('Share'));
    await tester.tap(find.byTooltip('Rate'));
    await tester.tap(find.text('Check updates'));
    await messenger.handlePlatformMessage(channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('checking', true)), (_) {});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checking for updates'));
    await tester.tap(log);
    await tester.drag(find.byType(ListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Project page'));
    await tester.tap(find.text('Privacy'));
    expect(calls, ['share', 'scoring', 'check_update', 'update_log', 'project_home', 'privacyPolicy']);
  });
}
