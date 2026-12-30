import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/read_style.dart';
import 'package:funread_app_flutter/reader_layout.dart';

void main() {
  testWidgets('分屏边距滑杆保留加减按钮大小，放大字号时仍可调整并提交数值', (tester) async {
    const config = {'text': 0xff222222, 'accent': 0xff105ffa, 'labels': {'minus': '减', 'plus': '加'}};
    final saved = <int>[];
    var value = 100;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
      child: SizedBox(width: 200, child: StatefulBuilder(builder: (context, update) =>
        readingSlider(config, '上边距', value, 200, (n) {
          update(() => value = n);
          saved.add(n);
        }))),
    )))));
    await tester.pumpAndSettle();
    for (final action in ['加', '减']) {
      final button = find.byTooltip(action);
      expect(tester.getSize(button), const Size.square(44));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(saved, [101, 100]);
    final track = find.byType(Slider);
    expect(tester.getSize(track).width, 28);
    await tester.drag(track, const Offset(16, 0));
    await tester.pumpAndSettle();
    expect(saved.last, 200);
    expect(find.text('200'), findsOneWidget);
  });

  testWidgets('reader styles send slider units and keep tap, edit and add distinct', (tester) async {
    const channel = MethodChannel('funread/readStyle');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'limits': [45, 100, 20, 20], 'values': [13, 42, 7, 17], 'text': 0xff222222, 'accent': 0xff00aa44,
          'background': 0xffffffff, 'divider': 0xffdddddd, 'minus': pixel, 'plus': pixel,
          'checkFill': 0xffffffff, 'checkEdge': 0x30000000,
          'weight': 0, 'converter': 1, 'share': false, 'selected': 0, 'animation': 1,
          'styles': [{'name': 'Paper', 'color': 0xff123456}],
          'animations': ['Cover', 'Slide', 'Simulation', 'Scroll', 'None'],
          'options': {'indent': ['Zero', 'Two']},
          'labels': {for (final key in ['weight', 'weightText', 'font', 'indent', 'converter', 'padding',
            'tips', 'size', 'letters', 'lines', 'paragraphs', 'animation', 'styles', 'share', 'minus',
            'plus', 'add']) key: key},
        };
      }
      if (call.method == 'preview') return pixel;
      if (call.method != 'height') calls.add(call);
      if (call.method == 'share') return {'share': true, 'values': [20, 50, 10, 0]};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 320, height: 540, child: ReaderLayoutPanel.style()))));
    await tester.pumpAndSettle();
    for (final value in ['18', '-0.08', '-0.3', '1.7']) {
      expect(find.text(value), findsOneWidget);
    }
    final indent = find.text('indent', findRichText: true);
    final tips = find.text('tips', findRichText: true);
    expect(tester.getCenter(indent).dy, tester.getCenter(tips).dy);
    expect(tester.getCenter(find.text('Slide')).dy, tester.getCenter(find.text('Scroll')).dy);
    // The trailing buttons receive the spare physical pixels at either density.
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final (density, widths) in [(1.0, [59, 59, 60, 60, 60]), (3.0, [178, 179, 179, 179, 179])]) {
      tester.view.devicePixelRatio = density;
      await tester.pumpAndSettle();
      for (final (i, label) in ['Cover', 'Slide', 'Simulation', 'Scroll', 'None'].indexed) {
        final tap = find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;
        expect(tester.getSize(tap).width * density, closeTo(widths[i], .001));
      }
    }
    final paper = find.text('Paper');
    expect(tester.widget<Text>(paper).style?.fontSize, 15);
    expect(tester.getSize(paper).height, lessThan(48));
    final preview = find.ancestor(of: paper, matching: find.byType(InkWell)).first;
    expect(tester.getCenter(paper), tester.getCenter(preview));
    await tester.tap(find.byTooltip('plus').first);
    await tester.pumpAndSettle();
    expect(calls.single.arguments, {'index': 0, 'value': 14});
    await tester.tap(find.text('indent', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, 1);
    await tester.tap(find.text('Slide'));
    await tester.tap(find.text('Scroll'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, 3);
    final share = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(share.checkColor, const Color(0xff00aa44));
    expect(share.fillColor!.resolve({}), Colors.white);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    await tester.tap(find.text('Paper'));
    await tester.longPress(find.text('Paper'));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['edge', 'indent', 'animation', 'share', 'select', 'edit', 'add']);
  });

  for (final values in [[199], [0, 10, 20, 30, 260]]) {
    testWidgets('manga panel commits only released sliders and step actions (${values.length})', (tester) async {
      const channel = MethodChannel('funread/mangaFilter');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {
            'limits': List.filled(values.length, 255),
            if (values.length == 1) 'values': values else 'saved': '{"l":0,"r":10,"g":20,"b":30,"a":260}',
            'text': 0xff222222, 'accent': 0xff00aa44, 'background': 0xffffffff,
            'minus': pixel, 'plus': pixel,
            'labels': {for (final key in ['minus', 'plus', 'color', 'brightness', 'epaper', 'threshold']) key: key},
          };
        }
        if (call.method != 'height') calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: Center(
        child: SizedBox(width: 288, height: 320, child: ReaderLayoutPanel.manga()))));
      await tester.pumpAndSettle();
      if (values.length > 1) {
        expect(calls.single.method, 'draft');
        expect(jsonDecode(calls.single.arguments), {'a': 255, 'b': 30, 'g': 20, 'l': 0, 'r': 10});
        calls.clear();
      }
      expect(find.text(values.length == 1 ? 'threshold' : 'brightness'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(values.length));
      final last = tester.widget<Slider>(find.byType(Slider).last);
      expect(last.value, values.length == 1 ? 199 : 255);
      last.onChanged!(221);
      await tester.pump();
      expect(find.text('221'), findsOneWidget);
      expect(calls, isEmpty);
      last.onChangeEnd!(221);
      await tester.pumpAndSettle();
      if (values.length == 1) {
        expect(calls.single.arguments, {'index': 0, 'value': 221});
      } else {
        expect(calls.single.method, 'preview');
        expect(calls.single.arguments['brightness'], 0);
        expect(jsonDecode(calls.single.arguments['color']), {'a': 221, 'b': 30, 'g': 20, 'l': 0, 'r': 10});
      }
      await tester.tap(find.byTooltip('minus').first);
      await tester.pumpAndSettle();
      if (values.length == 1) {
        expect(calls.last.arguments, {'index': 0, 'value': 220});
      } else {
        expect(calls.last.arguments['brightness'], 0);
        expect(calls.last.arguments['color'], calls.first.arguments['color']);
      }
    });
  }

  testWidgets('title and footer changes use the correct slot and show cleared duplicates', (tester) async {
    const channel = MethodChannel('funread/tips');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final choices = {
      'header': 0, 'footer': 0, 'color': 0, 'dividerColor': 0x123456,
      'slots': [2, 0, 0, 0, 0, -1],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'background': 0xffffffff, 'text': 0xff202020, 'accent': 0xff00aa44,
          'mode': 0, 'limits': [10, 100, 100], 'values': [12, 42, 43], 'minus': pixel, 'plus': pixel,
          'labels': {for (final key in ['title', 'start', 'center', 'hide', 'size', 'top', 'bottom',
            'minus', 'plus', 'header', 'footer', 'both', 'visibility', 'left', 'middle', 'right',
            'color', 'dividerColor']) key: key},
          'choices': choices, 'options': {
            'slots': ['-', 'book', 'chapter', 'time', 'battery', 'percent', 'page', 'progress', 'total', 'both', 'clock', 'full'],
            'header': ['auto', 'show', 'hide'], 'footer': ['show', 'hide'],
            'color': ['default', 'custom'], 'dividerColor': ['follow', 'default', 'custom'],
          },
        };
      }
      if (call.method == 'pickOption') {
        final items = call.arguments['items'] as List;
        return items.contains('time') ? items.indexOf('time') : items.indexOf('custom');
      }
      if (call.method != 'height') calls.add(call);
      if (call.method == 'select' && call.arguments['field'] == 'slots') {
        return {...choices, 'slots': [0, 0, 0, 0, 0, 2]};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 288, height: 500, child: ReaderLayoutPanel(tips: true)))));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider).first).value, 10);
    await tester.tap(find.text('center'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'mode');
    expect(calls.single.arguments, 1);
    await tester.tap(find.byTooltip('minus').first);
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'index': 0, 'value': 9});
    await tester.ensureVisible(find.text('right').last);
    await tester.tap(find.text('right').last);
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'field': 'slots', 'index': 2, 'slot': 5});
    expect(tester.getTopLeft(find.text('time')).dy, greaterThan(tester.getTopLeft(find.text('footer')).dy));
    await tester.ensureVisible(find.text('#123456'));
    await tester.tap(find.text('#123456'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'field': 'dividerColor', 'index': 2});
  });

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
          'limits': [100, 100, 100, 100, 200, 100, 100, 100, 100, 100, 100, 100],
          'header': true, 'footer': false, 'values': [-2, 1, 2, 3, 150, 150, 6, 7, 8, 9, 10, 11],
          'minus': pixel, 'plus': pixel,
        };
      }
      if (call.method != 'height') calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 280, height: 500, child: ReaderLayoutPanel()))));
    await tester.pumpAndSettle();
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.length, 12);
    expect(tester.getTopLeft(find.byType(Slider).at(1)).dy -
        tester.getTopLeft(find.byType(Slider).first).dy, 44);
    // The body and footer titles each occupy 47 dp including their padding.
    for (final section in [4, 8]) {
      final gap = tester.getCenter(find.byType(Slider).at(section)).dy -
          tester.getCenter(find.byType(Slider).at(section - 1)).dy;
      expect(gap, 44 + 47);
    }
    expect(tester.widget<Text>(find.text('上').first).style?.fontSize, 14);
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
