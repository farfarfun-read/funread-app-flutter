import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/narration_panel.dart';
import 'package:funread_app_flutter/reader_theme.dart' show ReaderSliderThumb, ReaderSwitch;

class _Voice {
  int minutes = 0, speed = 5;
  final saved = <int>[];
  final actions = <String>[];
  bool playing = true, system = true;

  Widget panel({double scale = 1, Map<String, dynamic> labels = const {}}) => AppLabels(
    labels: labels,
    child: MaterialApp(home: Scaffold(body: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale), size: const Size(320, 640)),
      child: Align(alignment: Alignment.bottomCenter, child: StatefulBuilder(builder: (context, refresh) =>
        NarrationPanel(
          playing: playing, minutes: minutes, followSystem: system, speed: speed,
          background: Colors.white, accent: Colors.blue, colors: const {},
          onToggle: () => refresh(() => playing = !playing),
          onStop: () => actions.add('stop'),
          onParagraph: (step) => actions.add('paragraph $step'),
          onChapter: (step) => actions.add('chapter $step'),
          onTimer: (value) => refresh(() => minutes = value),
          onSaveTimer: saved.add,
          onRate: (follow, value) async => refresh(() {
            system = follow;
            speed = value;
          }),
          onContents: () => actions.add('toc'), onMenu: () => actions.add('menu'),
          onBackground: () => actions.add('background'), onSettings: () => actions.add('settings'),
        ),
      )),
    ))),
  );
}

void main() {
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('定时拖动和快捷选项只影响当前会话，点闹钟后才更新默认值', (tester) async {
    final voice = _Voice();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(voice.panel());
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(NarrationPanel)).height, 225);
    expect(tester.getSize(find.text('上一章')).height, 22);
    expect(tester.getSize(find.text('下一章')).height, 22);
    expect(tester.getCenter(find.text('上一章')).dy, 441);
    expect(tester.getCenter(find.text('0 分钟')).dy, 483);
    final track = find.descendant(of: find.byType(ReaderSwitch), matching: find.byType(AnimatedContainer));
    expect(tester.getSize(track), const Size(22, 14));
    expect(tester.getCenter(track), tester.getCenter(find.byType(Switch)));
    expect(tester.getSize(find.byType(Switch)), const Size(46, 43));
    final speedStyle = SliderTheme.of(tester.element(find.byType(Slider).last));
    expect(speedStyle.thumbShape, isA<ReaderSliderThumb>());
    expect(speedStyle.disabledActiveTrackColor, speedStyle.disabledInactiveTrackColor);
    for (final (name, x) in [('上一句', 91), ('暂停', 137), ('停止', 183), ('下一句', 229)]) {
      expect(tester.getCenter(find.byTooltip(name)), Offset(x.toDouble(), 442));
    }
    expect(tester.getCenter(find.byTooltip('定时')), const Offset(37, 484));
    expect(tester.getCenter(find.byTooltip('语速加')), const Offset(283, 563));
    final timer = find.byType(Slider).first;
    await tap(tester, timer);
    expect(voice.minutes, 90);
    expect(voice.saved, isEmpty);
    await tap(tester, find.text('90 分钟'));
    for (final value in [0, 5, 10, 15, 30, 60, 90, 180]) {
      expect(find.text('$value 分钟'), findsWidgets);
    }
    await tap(tester, find.text('180 分钟'));
    expect(voice.minutes, 180);
    expect(voice.saved, isEmpty);
    await tap(tester, find.byTooltip('定时'));
    expect(voice.saved, [180]);
    expect(find.text('保存设定时间成功！'), findsOneWidget);
    await tap(tester, find.text('设置'));
    expect(voice.actions, ['settings']);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('保存设定时间成功！'), findsNothing);
    await tap(tester, find.text('180 分钟'));
    await tap(tester, find.text('0 分钟'));
    expect(voice.minutes, 0);
    expect(voice.saved, [180]);
  });

  testWidgets('语速以 0.1 为步长，跟随系统时禁用手动调速', (tester) async {
    final voice = _Voice()..speed = 0;
    await tester.pumpWidget(voice.panel());
    await tester.pumpAndSettle();
    final slider = find.byType(Slider).last;
    IconButton control(String label) =>
        tester.widget(find.byWidgetPredicate((node) => node is IconButton && node.tooltip == label));
    expect(tester.widget<Slider>(slider).onChanged, isNull);
    expect(control('语速加').onPressed, isNull);
    await tap(tester, find.text('跟随系统'));
    expect(control('语速减').onPressed, isNull);
    await tap(tester, find.byTooltip('语速加'));
    expect(voice.speed, 1);
    expect(find.text('朗读语速 0.6'), findsOneWidget);
    await tester.drag(slider, const Offset(450, 0));
    await tester.pumpAndSettle();
    expect(voice.speed, 45);
    expect(find.text('朗读语速 5.0'), findsOneWidget);
    expect(control('语速加').onPressed, isNull);
    await tap(tester, find.byTooltip('语速减'));
    expect(voice.speed, 44);
    await tap(tester, find.byType(Switch));
    expect(tester.widget<Slider>(slider).onChanged, isNull);
    expect(find.text('朗读语速'), findsOneWidget);
  });

  testWidgets('小屏和双倍字号下各项操作可滚动访问，播放状态同步刷新', (tester) async {
    final voice = _Voice()..minutes = 180;
    await tester.binding.setSurfaceSize(const Size(320, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(voice.panel(scale: 2, labels: const {
      'flow_sys': 'Follow system settings', 'previous_chapter': 'Previous chapter',
      'read_aloud_speed': 'Narration speed', 'timer_m': '%d minutes', 'to_backstage': 'Background',
    }));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('暂停'));
    expect(voice.playing, isFalse);
    await tap(tester, find.byTooltip('播放'));
    expect(voice.playing, isTrue);
    await tap(tester, find.text('Previous chapter'));
    await tap(tester, find.byTooltip('上一句'));
    await tap(tester, find.byTooltip('下一句'));
    await tap(tester, find.text('下一章'));
    await tap(tester, find.byTooltip('停止'));
    await tap(tester, find.text('目录'));
    await tap(tester, find.text('主菜单'));
    await tap(tester, find.text('Background'));
    await tap(tester, find.text('设置'));
    expect(voice.actions, ['chapter -1', 'paragraph -1', 'paragraph 1', 'chapter 1', 'stop',
      'toc', 'menu', 'background', 'settings']);
    expect(tester.takeException(), isNull);
  });
}
