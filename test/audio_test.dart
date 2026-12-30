import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/audio.dart';
import 'package:funread_app_flutter/library_audio.dart';
import 'package:funread_app_flutter/speech_stream.dart' show onlineSpeechOffset;
import 'package:funread_app_flutter/source_reader.dart' show audioStreamHeaders, defaultUserAgent, sourceUserAgent;

class _AudioShelf extends Fake implements Library {
  static const origin = 'https://old.invalid';
  final lookups = <String>[];
  Map? provider;
  @override
  Future<void> Function()? onRuleHelpRead;
  @override
  int? sourceEditMaxLine;
  @override
  Future<Map?> findSource(bool rss, String key) async {
    lookups.add(key);
    return provider?['bookSourceUrl'] == key ? provider : null;
  }
  @override
  Future<List<Map>> publishedSources(String kind, List<Map> rows) async => rows;
  @override
  Future<List<Map>> rules(String kind) async => [];
  @override
  Future<Map> saveSourceDraft(bool rss, Map? original, Map draft) async =>
      provider = {...draft, 'lastUpdateTime': 2};
  final entries = <Map>[{'index': 0, 'title': '第一回 海上', 'url': '1', 'end': 120000}];
  final saved = <int>[];
  final bookmarks = <Map<String, dynamic>>[];
  @override
  bool get tocUiUseReplace => false;
  @override
  bool get audioPlayWakeLock => false;
  @override
  Future<void> displayTitles(Map book, List<Map> entries, {int? converter}) async {}
  @override
  Future<List<Map>> marks(Map book) async => bookmarks;
  @override
  Future<void> bookmark(Map chapter, int position, String text, String note) async {
    bookmarks.add({
      'chapterIndex': chapter['index'], 'chapterPos': position, 'chapterName': chapter['title'],
      'bookText': text, 'content': note,
    });
  }
  @override
  Map get exportLabels => const {};
  @override
  Future<Map> reader(String mode, String url, {int? active}) async => {
    'book': {'bookUrl': url, 'name': '夜航', 'origin': origin, 'type': 32, 'durChapterIndex': 0},
    if (provider?['bookSourceUrl'] == origin) 'source': provider,
    'chapter': entries.first, 'count': 1, 'index': 0, 'visible': 1, 'position': saved.lastOrNull ?? 65234,
  };
  @override
  Future<List<Map>> directory(String url, [String query = '']) async => entries;
  @override
  Future<List> mediaList(String url) async => [];
  @override
  Future<void> progress(Map book, Map chapter, int offset, int time, {int? audioDuration}) async => saved.add(offset);
}

void main() {
  test('在线朗读按音频时长换算段内 UTF-16 位置，未知时长的流保持当前位置', () {
    const duration = Duration(seconds: 6);
    const time = Duration(milliseconds: 1500);
    final length = '😀清晨窗外细雨'.length;
    expect(onlineSpeechOffset(length, time, duration), 2);
    expect(onlineSpeechOffset(length, -time, duration), 0);
    expect(onlineSpeechOffset(length, duration * 2, duration), length);
    expect(onlineSpeechOffset(length, time, Duration.zero), isNull);
    expect(onlineSpeechOffset(length, time, null), isNull);
    expect(onlineSpeechOffset(0, time, duration), isNull);
  });

  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  testWidgets('有声书恢复与书签保留毫秒定位，长按停止留在原页，目录停止返回上一页，主动播放才取音频', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final root = Directory.systemTemp.createTempSync('funread-audio-');
    const files = MethodChannel('plugins.flutter.io/path_provider');
    const session = MethodChannel('com.ryanheise.audio_session');
    messenger.setMockMethodCallHandler(files, (call) async => root.path);
    messenger.setMockMethodCallHandler(session, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(files, null);
      messenger.setMockMethodCallHandler(session, null);
      root.deleteSync(recursive: true);
    });

    final db = _AudioShelf();
    await tester.binding.setSurfaceSize(const Size(412, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    Future<void> open(bool autoPlay) async {
      await tester.pumpWidget(MaterialApp(key: ValueKey(autoPlay), home: Scaffold(body: Builder(builder: (context) =>
          TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
            builder: (_) => LibraryAudio(library: db, url: 'test', autoPlay: autoPlay, useDefaultCover: true,
                colors: const {'background': 0xffffffff, 'primary': 0xff333333, 'accent': 0xff105ffa, 'secondary': 0xff999999}),
          )), child: const Text('听书'))))));
      await tester.tap(find.text('听书'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 80 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }
    await open(false);
    expect(find.text('第一回 海上'), findsOneWidget);
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('02:00'), findsOneWidget);
    expect(find.text('1.0X'), findsNothing);
    expect(db.saved.last, 65234);
    final seek = tester.widget<Slider>(find.byType(Slider));
    seek.onChanged!(34567);
    seek.onChangeEnd!(34567);
    await tester.pumpAndSettle();
    expect(db.saved.last, 34567);
    await tap(find.byTooltip('定时停止'));
    tester.widget<Slider>(find.byType(Slider).last).onChanged!(90);
    await tester.tapAt(const Offset(12, 160));
    await tester.pumpAndSettle();
    expect(find.text('90m'), findsOneWidget);
    await tester.longPress(find.byTooltip('播放'));
    await tester.pumpAndSettle();
    expect(find.text('00:34'), findsOneWidget);
    expect(find.text('90m'), findsOneWidget);
    await tap(find.byTooltip('更多选项'));
    expect(find.text('添加书签'), findsNothing);
    expect(find.text('停止'), findsNothing);
    await tester.tapAt(const Offset(16, 560));
    await tester.pumpAndSettle();
    await tap(find.byTooltip('目录'));
    expect(find.byTooltip('添加书签'), findsNothing);
    await tap(find.text('书签'));
    await tap(find.byTooltip('添加书签'));
    expect(db.bookmarks.single, {
      'chapterIndex': 0, 'chapterPos': 34567, 'chapterName': '第一回 海上', 'bookText': '第一回 海上', 'content': '',
    });
    expect(find.text('第一回 海上'), findsNWidgets(2));
    await tap(find.byTooltip('更多选项'));
    await tap(find.text('停止'));
    for (var i = 0; i < 80 && find.byType(LibraryAudio).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pumpAndSettle();
    }
    expect(find.text('听书'), findsOneWidget);
    expect(db.saved.last, 34567);
    db.provider = {'bookSourceName': '旧书源', 'bookSourceUrl': _AudioShelf.origin, 'lastUpdateTime': 1};
    await open(false);
    expect(find.text('00:34'), findsOneWidget);
    expect(find.text('90m'), findsOneWidget);
    await tap(find.byTooltip('更多选项'));
    await tap(find.text('编辑书源'));
    await tester.enterText(find.byKey(const ValueKey((0, 'bookSourceUrl'))), 'https://new.invalid');
    await tap(find.byTooltip('保存'));
    expect(db.provider?['bookSourceUrl'], 'https://new.invalid');
    expect(db.lookups, [_AudioShelf.origin]);
    expect(find.textContaining('原书源已移除'), findsOneWidget);
    expect(find.text('00:34'), findsOneWidget);
    await tap(find.byTooltip('更多选项'));
    expect(find.text('编辑书源'), findsNothing);
    await tester.tapAt(const Offset(16, 560));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('播放'));
    await tester.pumpAndSettle();
    expect(find.textContaining('音频来源已删除'), findsOneWidget);
    await open(true);
    expect(find.textContaining('音频来源已删除'), findsOneWidget);
  });

  test('音频流播沿用书源公开请求头，重定向或分段播放不附带来源凭据和自定义 Range', () {
    addTearDown(() => sourceUserAgent = defaultUserAgent);
    sourceUserAgent = 'Reader/2';
    expect(audioStreamHeaders(const {}), {'user-agent': 'Reader/2'});
    expect(audioStreamHeaders(const {'header': '@js:throw Error()'}), {'user-agent': 'Reader/2'});
    const headers = {
      'User-Agent': 'Reader/3', 'Accept': 'audio/*', 'Accept-Language': 'zh-CN',
      'Cookie': 'sid=private', 'AUTHORIZATION': 'Bearer private', 'Proxy-Authorization': 'private',
      'Range': 'bytes=1-99', 'Host': 'another.invalid', 'X-Private': 'private',
    };
    for (final value in [headers, jsonEncode(headers)]) {
      expect(audioStreamHeaders({'header': value, #session: true}), {
        'user-agent': 'Reader/3', 'accept': 'audio/*', 'accept-language': 'zh-CN',
      });
    }
    expect(() => audioStreamHeaders(const {'header': {'Accept': 'audio/*\r\nCookie: sid=private'}}), throwsFormatException);
  });

  test('有声书速率按 0.1 调整，进度保留毫秒并限制在章节时长内', () {
    var speed = 1.0;
    for (var i = 0; i < 27; i++) {
      speed = audioRate(speed, 1);
    }
    expect(speed, 3.7);
    for (var i = 0; i < 39; i++) {
      speed = audioRate(speed, -1);
    }
    expect(speed, .1);
    expect(audioPosition(-5, 1500), 0);
    expect(audioPosition(1524, 1500), 1500);
    expect(audioPosition(1524, null), 1524);
    expect(audioPosition(1524, 0), 1524);
    expect(audioPosition(1 << 40, null), 0x7fffffff);
    final rows = [
      {'index': 0, 'url': '1', 'end': 7811},
      {'index': 1, 'url': '2', 'end': 2841},
    ];
    final state = {'index': 0, 'position': 3702, 'book': {'durChapterIndex': 0}, 'chapter': rows.first};
    expect(audioQueue(rows, state, null).offset, 3702);
    expect(audioQueue(rows, state, 12500).offset, 7811);
  });

  testWidgets('有声书初次打开保持待播放，四种模式和各按键可区分，拖动不会写入界面快照', (tester) async {
    final calls = <MethodCall>[];
    await tester.binding.setSurfaceSize(const Size(412, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const labels = {
      'cover': '封面', 'prev': '上一章', 'next': '下一章', 'play': '播放', 'pause': '暂停', 'more': '更多',
      'mode': '播放模式', 'faster': '加速', 'slower': '减速', 'timer': '定时', 'minutes': '%d 分钟', 'chapters': '目录',
    };
    const values = {'book': '夜航', 'title': '第一回 海上', 'track': 7, 'prev': false, 'next': false,
      'duration': 43200000, 'position': 42841678};
    Future<void> show(String mode, {double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: AudioView(
          config: const {'labels': labels, 'background': 0xff202124, 'accent': 0xff105ffa},
          values: Map.unmodifiable({...values, 'mode': mode}),
          menu: () {},
          send: (action, [value]) async {
            calls.add(MethodCall(action, value));
            return null;
          },
        ),
      )));
      await tester.pumpAndSettle();
    }
    for (final (mode, icon) in [('order', 'list_end_stop'), ('repeatOne', 'single_loop'),
        ('random', 'random'), ('repeat', 'list_loop')]) {
      await show(mode);
      final iconWidget = tester.widget<ImageIcon>(find.descendant(
          of: find.byTooltip('播放模式'), matching: find.byType(ImageIcon)));
      expect(iconWidget.image, AssetImage('assets/navigation/play_mode_$icon.png'));
      expect(iconWidget.useOriginalColors, isTrue);
    }
    expect(find.text('1.0X'), findsNothing);
    expect(find.text('11:54:01'), findsOneWidget);
    expect(find.byIcon(Icons.fast_forward), findsOneWidget);
    expect(find.byIcon(Icons.fast_rewind), findsOneWidget);
    await tester.tap(find.byTooltip('上一章'));
    await tester.tap(find.byTooltip('下一章'));
    expect(calls, isEmpty);
    for (final label in ['播放模式', '减速', '加速', '目录', '播放']) {
      await tester.tap(find.byTooltip(label));
    }
    expect(calls.map((c) => c.method), ['mode', 'slower', 'faster', 'chapters', 'play']);
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(12345);
    slider.onChangeEnd!(12345);
    expect(calls.last.arguments, {'track': 7, 'position': 12345});
    await tester.binding.setSurfaceSize(const Size(240, 540));
    await show('order', scale: 1.7);
    expect(tester.getSize(find.byType(Slider)).width, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('音频菜单按书源提供登录和编辑，播放链接未就绪时禁用复制，离线仍可看日志', (tester) async {
    final actions = <String?>[];
    Future<void> open(Map? source, {bool? wakeLock, bool canCopy = false, bool statusOnly = false}) async {
      await tester.pumpWidget(AppLabels(labels: const {'login': 'Login', 'log': 'Logs'}, child: MaterialApp(
        home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () async {
          final action = await showAudioActions(context, source: source, canCopy: canCopy, wakeLock: wakeLock,
              statusOnly: statusOnly);
          actions.add(action);
        }, child: const Text('菜单')))),
      )));
      await tester.tap(find.text('菜单'));
      await tester.pumpAndSettle();
    }
    Future<void> choose(String title) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    await open({'bookSourceUrl': 'https://example.test', 'loginUrl': '/login'}, wakeLock: true);
    expect(find.text('编辑书源'), findsOneWidget);
    expect(find.text('目录'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getRect(find.byType(PopupMenuItem<String>).first), const Rect.fromLTWH(604, 52, 196, 48));
    Finder lock(bool checked) => find.ancestor(of: find.text('音频服务唤醒锁'),
        matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.checked == checked));
    expect(lock(true), findsOneWidget);
    await choose('拷贝播放 URL');
    expect(actions, isEmpty);
    await choose('Login');
    await open({'bookSourceUrl': 'https://example.test', 'loginUrl': ' '}, canCopy: true);
    expect(find.text('Login'), findsNothing);
    await choose('编辑书源');
    await open(null);
    expect(find.text('Login'), findsNothing);
    expect(find.text('编辑书源'), findsNothing);
    expect(find.text('音频服务唤醒锁'), findsNothing);
    await choose('Logs');
    expect(actions, ['login', 'edit_book_source', 'log']);
    await open(null, wakeLock: true, statusOnly: true);
    expect(find.text('添加书签'), findsOneWidget);
    await choose('停止');
    expect(actions.last, 'stop');
    await open(null, wakeLock: false);
    expect(lock(false), findsOneWidget);
    await choose('音频服务唤醒锁');
    expect(actions.last, 'audioPlayWakeLock');
    tester.view.physicalSize = const Size(320, 640) * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    await open(null);
    await choose('目录');
    expect(actions.last, 'chapter_list');
  });

  testWidgets('定时浮层与标题栏按安全边距布局，放大字号不遮住速度或定时', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show({bool night = false, double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: night ? Brightness.dark : Brightness.light),
        home: MediaQuery(
          data: MediaQueryData.fromView(tester.view).copyWith(textScaler: TextScaler.linear(scale)),
          child: AudioView(
            config: const {
              'labels': {'minutes': '%d 分钟', 'timer': '定时', 'changeSource': '换源', 'more': '更多', 'play': '播放',
                'mode': '播放模式', 'prev': '上一章', 'next': '下一章', 'chapters': '目录', 'slower': '减速', 'faster': '加速'},
              'background': 0xfff6f7fb, 'accent': 0xff105ffa,
            },
            values: {'book': '夜航526', 'title': '第一回 海上', 'speed': 1.1, 'minutes': 180, 'cover': pixel},
            menu: () {}, send: (key, [value]) async => key == 'timer' ? 90 : null,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }
    await show();
    expect(tester.getCenter(find.byType(BackButton)), const Offset(28, 52));
    expect(tester.getCenter(find.byTooltip('换源')), const Offset(348, 52));
    expect(tester.getCenter(find.byTooltip('播放模式')), const Offset(39, 710));
    expect(tester.getTopLeft(find.text('夜航526')), const Offset(72, 37));
    expect(tester.getTopLeft(find.text('180m')).dy, 96);
    expect(tester.getTopLeft(find.text('1.1X')).dy, 96);
    expect(tester.getCenter(find.byType(ClipOval)), const Offset(206, 424));
    expect(tester.getCenter(find.byType(Slider)).dy, 779);
    expect(tester.widget<ImageIcon>(find.descendant(of: find.byTooltip('定时'), matching: find.byType(ImageIcon))).image,
        const AssetImage('assets/navigation/timer_black_24dp.png'));
    for (final label in ['播放模式', '定时', '目录', '换源']) {
      final image = tester.widget<Image>(find.descendant(of: find.byTooltip(label), matching: find.byType(Image)));
      expect(image.color, label == '换源' ? Colors.white : null);
    }
    await tester.tap(find.byTooltip('定时'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Slider).last), const Rect.fromLTRB(8, 783, 404, 807));
    expect(tester.getTopLeft(find.text('90 分钟')).dy, 761);
    await tester.tapAt(const Offset(12, 160));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(240, 560);
    await show(night: true, scale: 2);
    expect(tester.getRect(find.text('180m')).right, lessThan(tester.getRect(find.text('1.1X')).left));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(824, 1784);
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 48);
    await show();
    expect(tester.getCenter(find.byType(ClipOval)), const Offset(206, 423.5));
    expect(tester.getCenter(find.byType(Slider)).dy, 779.5);
    tester.view.devicePixelRatio = 1.5;
    tester.view.physicalSize = const Size(618, 1338);
    tester.view.padding = const FakeViewPadding(top: 36, bottom: 36);
    await show();
    expect(tester.getCenter(find.byType(Slider)).dy * 1.5, closeTo(1169, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('audio seek keeps milliseconds during updates and timer sends each change', (tester) async {
    final calls = <MethodCall>[];
    const actions = [
      'changeSource',
      'more',
      'login',
      'copyUrl',
      'editSource',
      'wakeLock',
      'log',
      'timer',
      'mode',
      'slower',
      'prev',
      'play',
      'pause',
      'next',
      'faster',
      'chapters',
      'LIST_END_STOP',
    ];
    final config = <String, dynamic>{
      'text': 0xff222222,
      'background': 0xffffffff,
      'secondary': 0xff222222,
      'accent': 0xff006622,
      'labels': {'minutes': '%d min', for (final key in actions) key: key},
      'icons': {for (final key in actions) key: pixel},
      'values': {
        'book': 'Book',
        'speed': 1.1,
        'title': '音频',
        'duration': 4200000,
        'prev': false,
        'position': 12345,
        'buffer': 23456,
        'track': 1,
      },
    };
    config['fallback'] = pixel;
    final state = Map<String, dynamic>.from(config['values']);
    Future<void> show([Map<String, dynamic> changes = const {}]) => tester.pumpWidget(
      MaterialApp(
        home: AudioView(
          config: config,
          values: {...(state..addAll(changes))},
          menu: () => calls.add(const MethodCall('menu')),
          send: (method, [value]) async {
            calls.add(MethodCall(method, value));
            return method == 'timer' ? 15 : null;
          },
        ),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await show();
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && find.byTooltip('play').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.descendant(of: find.byType(ClipOval), matching: find.byType(Image)), findsOneWidget);
    expect(tester.getCenter(find.text('音频')).dx, 160);
    expect(tester.getSize(find.byTooltip('play')).width, 56);
    expect(tester.getCenter(find.byTooltip('play')).dx, 182);
    await tester.longPress(find.byTooltip('play'));
    expect(calls.single.method, 'stop');
    calls.clear();
    expect(tester.getSize(find.byType(Slider)).height, 25);
    Slider seek() => tester.widget<Slider>(find.byType(Slider).first);
    expect(seek().secondaryTrackValue, 23456);
    expect(find.text('1.1X'), findsOneWidget);
    expect(find.text('1:10:00'), findsOneWidget);
    expect(find.text('00:12'), findsOneWidget);
    seek().onChanged!(3661987);
    await show({'position': 20000, 'playing': true});
    await tester.pumpAndSettle();
    expect(find.text('1:01:01'), findsOneWidget);
    expect(seek().value, 3661987);
    expect(calls, isEmpty);
    seek().onChangeEnd!(3661987);
    expect(calls.single.arguments, {'track': 1, 'position': 3661987});
    final previous = seek();
    previous.onChanged!(420000);
    await show({'track': 2, 'position': 4000});
    await tester.pumpAndSettle();
    previous.onChangeEnd!(420000);
    await tester.pump();
    expect(seek().value, 4000);
    expect(calls, hasLength(1));
    await tester.longPress(find.byTooltip('pause'));
    expect(calls.last.method, 'stop');
    tester.view.padding = FakeViewPadding(bottom: 48 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await tester.pump();
    await tester.tap(find.byTooltip('timer'));
    await tester.pumpAndSettle();
    expect(find.text('15 min'), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(Slider).last).dy, lessThan(640 - 48 - 56));
    tester.widget<Slider>(find.byType(Slider).last).onChanged!(34);
    await tester.pump();
    expect(find.text('34 min'), findsOneWidget);
    expect(calls.last.method, 'minutes');
    expect(calls.last.arguments, 34);
    await tester.tapAt(const Offset(80, 200));
    await tester.pumpAndSettle();
    await tester.drag(find.byTooltip('faster'), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('pause')).dx, 182);
    await tester.binding.setSurfaceSize(const Size(400, 640));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('pause')).dx, 200);
    await tester.tap(find.byTooltip('chapters'));
    expect(calls.last.method, 'chapters');
    expect(find.text('Book'), findsOneWidget);
    await tester.tap(find.byTooltip('changeSource'));
    expect(calls.last.method, 'changeSource');
    await tester.tap(find.byTooltip('more'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'menu');
    await tester.tap(find.byType(BackButton));
    expect(calls.last.method, 'back');
  });
}
