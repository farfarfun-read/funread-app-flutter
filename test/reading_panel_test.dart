import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/file_manager.dart';
import 'package:funread_app_flutter/library_contents.dart';
import 'package:funread_app_flutter/read_style.dart';
import 'package:funread_app_flutter/reader_background.dart';
import 'package:funread_app_flutter/reader_choice.dart';
import 'package:funread_app_flutter/reader_theme.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:funread_app_flutter/reading_settings.dart';

void main() {
  const colors = {
    'primary': 0xff2435c8, 'background': 0xffeceff8, 'dialog': 0xfff6f7fb,
    'text': 0xde000000, 'secondary': 0xa6000000, 'accent': 0xff105ffa,
  };

  testWidgets('字体选择弹窗只有一层遮罩，文件选择器叠加透明背景，点击空白逐层返回', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final fonts = readerDialog<void>(context: tester.element(find.byType(Scaffold)),
      builder: (_) => const Dialog(child: Text('字体')));
    await tester.pumpAndSettle();
    final parent = tester.element(find.text('字体'));
    Finder scrim(int value) => find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color.toARGB32() == value);
    expect(scrim(0x99000000), findsOneWidget);
    for (final picker in [true, false]) {
      final choice = fileActions(parent, colors, '选择', ['打开'], picker: picker);
      await tester.pumpAndSettle();
      expect(scrim(0x99000000), picker ? findsNothing : findsOneWidget);
      expect(scrim(0xb9000000), picker ? findsOneWidget : findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(await choice, isNull);
      expect(parent.mounted, isTrue);
      expect(scrim(0x99000000), findsOneWidget);
    }
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    await fonts;
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('两端对齐首字保留原始缩进宽度，跨页额外字距只分配给字间', (tester) async {
    for (final indent in [0, 1, 2, 3]) {
      final line = '${'　' * indent}甲乙';
      final width = 50.0 + indent * 20;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
        width: width, height: 40, child: ReadingPages(
          text: '$line丙', starts: [0, line.length], page: 0, mode: 0,
          style: const TextStyle(fontFamily: 'Ahem', fontSize: 20, height: 1, letterSpacing: 0),
          paper: Colors.white, align: TextAlign.justify, columnWidth: width, selectText: false,
          onSelection: (_, _, _) {}, onPage: (_) {}, onTap: (_) {},
        ),
      ))));
      final paragraph = tester.renderObject<RenderParagraph>(find.text(line));
      double x(int i) {
        final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).single;
        return paragraph.localToGlobal(Offset(box.left, 0)).dx;
      }
      expect(x(indent), closeTo(indent * 20, .001));
      expect(x(indent + 1), closeTo(width - 20, .001));
      expect(paragraph.text.toPlainText(), line);
    }
  });

  testWidgets('阅读选项共用 56dp 标题和 48dp 行，超时单选按钮与取消栏按原版对齐', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: const Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final dialog = find.byType(ReaderChoiceList);
    final options = readerChoice(context, '屏幕超时', screenTimeouts.values.toList(), colors: colors, selected: 0);
    await tester.pumpAndSettle();
    expect(tester.getRect(dialog), const Rect.fromLTWH(0, 144, 320, 352));
    expect(tester.getCenter(find.byIcon(Icons.radio_button_checked)), const Offset(36, 224));
    expect(tester.getCenter(find.text('常亮')).dy, 416);
    expect(tester.getCenter(find.text('取消')).dx, 276);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await options, isNull);
    final choose = readerChoice(context, '缩进', ['无缩进', '一字符缩进', '二字符缩进', '三字符缩进', '四字符缩进'], colors: colors);
    await tester.pumpAndSettle();
    expect(tester.getRect(dialog), const Rect.fromLTWH(0, 168, 320, 304));
    expect(tester.getRect(find.text('无缩进')), const Rect.fromLTWH(24, 236, 272, 24));
    await tester.tap(find.text('二字符缩进'));
    await tester.pumpAndSettle();
    expect(await choose, 2);
  });

  testWidgets('菜单和图片样式按字体保留文字行高，复选框和 48dp 点击范围不移动', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false), home: const Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final menu = readerToolbarMenu<int>(context: context, anchor: const Offset(320, 52), items: [
      readerMenuOption(Colors.black, 1, '添加书签'),
      readerMenuOption(Colors.black, 2, '替换净化', checked: true),
    ]);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text('添加书签')).height, 24);
    expect(tester.getSize(find.byType(PopupMenuItem<int>).first).height, 48);
    expect(tester.getCenter(find.text('替换净化')).dy, tester.getCenter(find.byIcon(Icons.check_box)).dy);
    await tester.tap(find.text('替换净化'));
    await tester.pumpAndSettle();
    expect(await menu, 2);
    final style = readerChoice(context, '图片样式', ['DEFAULT', 'FULL', 'TEXT', 'SINGLE'], colors: colors);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('DEFAULT')), const Rect.fromLTWH(24, 261, 272, 22));
    expect(tester.getCenter(find.text('SINGLE')).dy, 416);
    await tester.tap(find.text('SINGLE'));
    await tester.pumpAndSettle();
    expect(await style, 3);
  });

  testWidgets('两倍字号的长标题可随选项滚动，取消和最后一项仍可操作', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: false),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!,
      ), home: const Scaffold(),
    ));
    final options = readerChoice(tester.element(find.byType(Scaffold)),
        'Trang kép trên máy tính bảng/màn hình ngang',
        ['Toàn cục một trang', 'Toàn cục hai trang', 'Hai trang khi xoay ngang', 'Máy tính bảng/Xoay ngang hai trang'],
        selected: 2);
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(ReaderChoiceList), matching: find.byType(Scrollable));
    final cancel = tester.getRect(find.text('取消'));
    final last = find.text('Máy tính bảng/Xoay ngang hai trang');
    await tester.scrollUntilVisible(last, 120, scrollable: list);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('取消')), cancel);
    await tester.tapAt(tester.getRect(last).intersect(tester.getRect(list)).center);
    await tester.pumpAndSettle();
    expect(await options, 3);
  });

  testWidgets('八种语言按原版顺序显示超时和双页选项，窄屏长文本不挡标题，保存值不随翻译变化', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final locale in ['zh', 'zh_HK', 'zh_TW', 'en', 'es', 'pt', 'ja', 'vi']) {
      final Map<String, dynamic> labels = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      final updates = <Map>[];
      await tester.pumpWidget(AppLabels(labels: labels, child: MaterialApp(
        key: ValueKey(locale), theme: ThemeData(useMaterial3: false),
        home: Scaffold(body: ReadingPanel(
          style: const {'keepLight': '300', 'doubleHorizontalPage': '2'},
          dark: false, size: 22, appearance: false, colors: colors, root: 'unused',
          preview: (style) => updates.add({...style}),
        )),
      )));

      Future<void> select(String title, String array, int count) async {
        final choices = [for (var i = 0; i < count; i++) labels['${array}_$i'] as String];
        final row = find.text(labels[title]);
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(tester.getRect(row).right, lessThan(tester.getRect(find.text(choices[2])).left));
        await tester.tap(row);
        await tester.pumpAndSettle();
        final dialog = find.byType(ReaderChoiceList);
        final config = tester.widget<ReaderChoiceList>(dialog).config;
        expect(config['items'], choices);
        expect(config['selected'], 2);
        final list = find.descendant(of: dialog, matching: find.byType(Scrollable));
        final option = find.descendant(of: list, matching: find.text(choices.last));
        await tester.scrollUntilVisible(option, 80, scrollable: list);
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getRect(option).intersect(tester.getRect(list)).center);
        await tester.pumpAndSettle();
        expect(find.text(choices.last), findsWidgets);
      }

      await select('keep_light', 'screen_time_out', 5);
      expect(updates.single['keepLight'], '-1');
      await select('double_page_horizontal', 'double_page_title', 4);
      expect(updates.last['doubleHorizontalPage'], '3');
      expect(tester.takeException(), isNull, reason: locale);
    }
  });

  testWidgets('阅读面板留出系统栏，样式与背景复用原版控件高度，弹窗关闭后恢复图标', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    final previews = <Map>[];
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: false),
      home: const AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark, child: Scaffold(body: SizedBox.expand()),
      ),
    ));
    final result = readerSheet<Map>(
      tester.element(find.byType(Scaffold)),
      ReadingPanel(style: const {}, dark: false, size: 22, appearance: true, colors: colors,
          root: 'unused', preview: (style) => previews.add({...style})),
      panelColor: Color(colors['background']!),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ReadStyleControls)), const Rect.fromLTWH(0, 172, 320, 444));
    expect(tester.getCenter(find.byType(Slider).first).dy, 254);
    await tester.tap(find.bySemanticsLabel('缩进'));
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    await tester.tap(find.text('三字符缩进'));
    await tester.pumpAndSettle();
    expect(previews.last['indent'], 3);
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    await tester.longPress(find.text('纸张'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ReaderBackgroundControls)), const Rect.fromLTWH(0, 264, 320, 352));
    expect(tester.getCenter(find.byType(Slider)).dy, 466);
    await tester.tap(find.byTooltip('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网络导入'));
    await tester.pumpAndSettle();
    expect(find.text('输入地址'), findsOneWidget);
    final address = find.byType(TextFormField);
    final field = tester.getRect(address);
    expect(field.left, 28);
    expect(field.right, 292);
    expect(tester.widget<TextField>(find.descendant(of: address, matching: find.byType(TextField))).keyboardType,
        TextInputType.url);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.enterText(address, 'https://example.invalid/read-config.zip');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderBackgroundControls), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((await result)!['indent'], 3);
  });
}
