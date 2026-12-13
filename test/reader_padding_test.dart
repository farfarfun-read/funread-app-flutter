import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_padding.dart';

void main() {
  testWidgets('reader margins clamp, preview, apply and distinguish header and footer', (tester) async {
    const channel = MethodChannel('funread/padding');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'text': 0xff333333, 'secondary': 0xff777777, 'accent': 0xff006622,
          'labels': {'header': '页眉', 'body': '正文', 'footer': '页脚', 'line': '显示线',
            'top': '上', 'left': '左', 'right': '右', 'bottom': '下', 'minus': '减', 'plus': '加'},
          'header': true, 'footer': false, 'values': [-2, 1, 2, 3, 150, 150, 6, 7, 8, 9, 10, 11],
          'minus': pixel, 'plus': pixel,
        };
      }
      if (call.method != 'height') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 280, height: 500, child: ReaderPaddingPanel()))));
    await tester.pumpAndSettle();
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.length, 12);
    expect(tester.getTopLeft(find.byType(Slider).at(1)).dy -
        tester.getTopLeft(find.byType(Slider).first).dy, 44);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).checkColor, const Color(0xff006622));
    expect(sliders[0].value, 0);
    expect(sliders[4].max, 200);
    expect(sliders[5].value, 100);
    sliders[4].onChanged!(184);
    await tester.pump();
    expect(find.text('184'), findsOneWidget);
    expect(calls, isEmpty);
    sliders[4].onChangeEnd!(184);
    await tester.pump();
    expect(calls.single.arguments, {'index': 4, 'value': 184});
    await tester.tap(find.byTooltip('减').first);
    expect(calls.last.arguments, {'index': 0, 'value': 0});
    await tester.tap(find.byTooltip('加').first);
    expect(calls.last.arguments, {'index': 0, 'value': 1});
    await tester.tap(find.byType(Checkbox).first);
    expect(calls.last.method, 'header');
    expect(calls.last.arguments, false);
    await tester.ensureVisible(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).last);
    expect(calls.last.method, 'footer');
    expect(calls.last.arguments, true);
  });
}
