import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/aloud_config.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/app_labels.dart';
import 'package:funread_app_flutter/library_audio.dart';
import 'package:funread_app_flutter/library_manga.dart';
import 'package:funread_app_flutter/manga_footer.dart';
import 'package:funread_app_flutter/manga_pages.dart';
import 'package:funread_app_flutter/manga_settings.dart';
import 'package:funread_app_flutter/narration_panel.dart';
import 'package:funread_app_flutter/number_picker.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/library_reader.dart';
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/reading_pages.dart';
import 'package:funread_app_flutter/reading_settings.dart';
import 'package:funread_app_flutter/speech_picker.dart';

class _Books extends Fake implements Library {
  @override
  String get directoryPath => 'unused';
  final bookInfo = <String, dynamic>{
    'bookUrl': 'sample.txt',
    'name': '山海',
    'author': '甲',
    'origin': 'loc_book',
    'type': 0,
  };
  final entries = <Map<String, dynamic>>[
    {'index': 0, 'title': '第一章', 'url': 'a'},
    {'index': 1, 'title': '第二章', 'url': 'b'},
    {'index': 2, 'title': '第三章', 'url': 'c'},
  ];
  final bodies = ['😀雪正落', '山中有雪，海上有雪', '明月'];
  final saved = <(int, int)>[];
  final times = <(String, int, int)>[];
  final bookmarks = <Map<String, dynamic>>[];
  bool failRead = false;
  int? visible;
  Completer<void>? pending;

  @override
  Future<Map> reader(String mode, String url, {int? active}) async {
    final (index, position) = saved.lastOrNull ?? (0, 0);
    return {
      'book': {...bookInfo, 'durChapterIndex': index},
      if (entries.isNotEmpty) 'chapter': entries[index],
      'count': entries.length,
      'index': index,
      'visible': visible ?? entries.length,
      'position': position,
    };
  }

  @override
  Future<List<Map>> directory(String url, [String query = '']) async => entries;
  @override
  Future<Map?> book(String url) async => bookInfo;
  @override
  Future<void> bookAnimation(Map book, int? mode) async {
    expect(mode, isNull);
    bookInfo.remove('readConfig');
  }
  @override
  Future<Map> source(bool rss, String key) async => throw const FormatException('来源已删除');
  @override
  Future<List<Map>> readingDirectory(Map book, {int? converter}) async => entries;
  @override
  bool get tocUiUseReplace => false;
  @override
  Future<void> displayTitles(Map book, List<Map> entries, {int? converter}) async {}
  @override
  Future<List<String>> filtered(Map book, List<String> text, {
    bool title = false, String chapter = '', bool useReplace = true, int? converter,
  }) async => text;
  @override
  Future<FilteredChapter> filteredChapter(Map book, Map row, String text, {
    List<int> anchors = const [], bool useReplace = true, int? converter,
  }) async => (text: text, effective: <int>[], titleOffset: null, anchors: anchors, prefix: 0, onlineSpaces: false, conversion: const []);
  @override
  Future<String> localChapter(Map entry) async {
    if (failRead) throw const FormatException('章节暂不可用');
    if (pending != null) await pending!.future;
    return bodies[entry['index']];
  }

  @override
  Future<List<Map>> rules(String kind) async => [];
  @override
  Future<List<Map>> speechEngines() async => [{'id': 123, 'name': '受限语音'}];
  @override
  Future<int> reindexText(Map chapter, String value, {bool charset = false, int? pages}) async {
    expect(charset, isTrue);
    expect(chapter['url'], entries[saved.lastOrNull?.$1 ?? 0]['url']);
    bookInfo['charset'] = value;
    return chapter['index'];
  }
  @override
  Future<List> mediaList(String url) async => [];
  @override
  Future<void> progress(Map book, Map chapter, int offset, int time, {int? audioDuration}) async {
    saved.add((chapter['index'] as int, offset));
  }

  @override
  Future<void> elapsed(String name, int start, int end) async {
    times.add((name, start, end));
  }

  @override
  Future<List<Map>> marks(Map book) async => bookmarks;
  @override
  Future<void> bookmark(Map chapter, int position, String text, String note) async {
    bookmarks.add({
      'chapterIndex': chapter['index'],
      'chapterPos': position,
      'chapterName': chapter['title'],
      'bookText': text,
      'content': note,
    });
  }
}

class _SpeechBooks extends _Books {
  Completer<void>? committing;

  @override
  Future<void> progress(Map book, Map chapter, int offset, int time, {int? audioDuration}) async {
    if (committing != null) await committing!.future;
    await super.progress(book, chapter, offset, time, audioDuration: audioDuration);
  }

  @override
  Map get exportLabels => const {};
  @override
  bool get ignoreAudioFocus => false;
  @override
  bool get readAloudWakeLock => false;
  @override
  bool get pauseReadAloudWhilePhoneCalls => false;
}

// Trace the first account check inside syncSavedBook without making a network
// request. The HTTPS transport and account checks run in dav_transport_test.
class _SpeechAccount extends Fake implements Map<String, String> {
  int checks = 0;
  @override
  String? operator [](Object? key) {
    if (key == 'funread.webdav') checks++;
    return null;
  }
}

class _ReaderSpeech {
  final WidgetTester tester;
  final buttons = ReaderMediaButtons(() => fail('应使用打开的阅读器'));
  final spoken = <String>[];
  final rates = <double>[];
  final engines = <String>[];
  Completer<int>? active;
  static const tts = MethodChannel('flutter_tts');

  _ReaderSpeech(this.tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    const files = MethodChannel('plugins.flutter.io/path_provider');
    const session = MethodChannel('com.ryanheise.audio_session');
    final root = Directory.systemTemp.createTempSync('funread-voice-');
    buttons.configure({'readAloudByMediaButton': true});
    HardwareKeyboard.instance.addHandler(buttons.handleKey);
    messenger.setMockMethodCallHandler(files, (call) async => root.path);
    messenger.setMockMethodCallHandler(session, (call) async => null);
    messenger.setMockMethodCallHandler(tts, (call) async {
      if (call.method == 'getDefaultEngine') return 'system.tts';
      if (call.method == 'setEngine') engines.add(call.arguments as String);
      if (call.method == 'setSpeechRate') rates.add(call.arguments as double);
      if (call.method == 'speak') {
        expect(active, isNull);
        spoken.add(call.arguments as String);
        active = Completer<int>();
        return active!.future;
      }
      if (call.method == 'stop') {
        active?.complete(0);
        active = null;
      }
      return 1;
    });
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      HardwareKeyboard.instance.removeHandler(buttons.handleKey);
      buttons.dispose();
      messenger.setMockMethodCallHandler(tts, null);
      messenger.setMockMethodCallHandler(files, null);
      messenger.setMockMethodCallHandler(session, null);
      root.deleteSync(recursive: true);
    });
  }

  Future<void> key(LogicalKeyboardKey code, PhysicalKeyboardKey physical) async {
    await tester.sendKeyEvent(code, physicalKey: physical);
    await tester.pumpAndSettle();
  }
  Future<void> play() => key(LogicalKeyboardKey.mediaPlay, PhysicalKeyboardKey.mediaPlay);
  Future<void> pause() => key(LogicalKeyboardKey.mediaPause, PhysicalKeyboardKey.mediaPause);
  Future<void> waitForSpeech() async {
    // Opening a new session clears temporary files outside the fake clock.
    for (var i = 0; i < 80 && active == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(active, isNotNull);
  }

  Future<void> event(String name, Object value) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      tts.name, tts.codec.encodeMethodCall(MethodCall('speak.$name', value)), null,
    );
    await tester.pumpAndSettle();
  }
}

class _RefreshingBooks extends _Books {
  final refreshes = <String?>[];

  @override
  Future<ChapterContent> chapterPage(Map entry) async => ChapterContent(await localChapter(entry));

  @override
  Future<int> refreshText(Map book, Map? chapter) async {
    expect(book['bookUrl'], bookInfo['bookUrl']);
    refreshes.add(chapter?['url']);
    if (entries.isEmpty) entries.add({'index': 0, 'title': '序章', 'url': 'recovered'});
    bodies[0] = '新版正文';
    return entries.length;
  }
}

class _SearchBooks extends _Books {
  Completer<void>? waitForOtherChapters;
  @override
  Future<String> localChapter(Map entry) async {
    if (entry['index'] > 0) await waitForOtherChapters?.future;
    return super.localChapter(entry);
  }

  @override
  Future<FilteredChapter> filteredChapter(Map book, Map row, String text, {
    List<int> anchors = const [], bool useReplace = true, int? converter,
  }) => super.filteredChapter(book, row, useReplace ? text.replaceAll('雪', '霜') : text, anchors: anchors);
}

class _OnlineBooks extends _Books {
  @override
  String get episodeExportFileName => '';

  String? edit;
  Map? activeSource;
  final disabled = <String>[];
  @override
  Future<Map> reader(String mode, String url, {int? active}) async =>
      {...await super.reader(mode, url, active: active), 'source': activeSource};

  @override
  Future<void> changeSources(bool rss, List<Map> rows, String action, {String? group}) async {
    expect(rss, isFalse);
    expect(action, '禁用');
    disabled.add(rows.single['bookSourceUrl']);
  }
  @override
  Future<String?> chapterEdit(Map row) async => edit;
  @override
  Future<String> originalChapter(Map entry) async => bodies[entry['index']];
  @override
  Future<String> localChapter(Map entry) async => edit ?? bodies[entry['index']];
  @override
  Future<void> editChapter(Map row, String? previous, String title, String? body) async {
    expect(previous, edit);
    edit = body;
  }

  final reads = <int>[];
  final pictures = <int>{};
  List? range;
  @override
  Future<List?> downloadRange(String url) async => range;
  @override
  Future<void> saveDownloadRange(String url, String first, String last) async {
    range = [first, last];
  }

  @override
  Future<Set<int>> cachedPages(String url) async => {0};
  @override
  Future<Set<int>> pictureChapters(String url) async => {...pictures};
  @override
  Future<Map> source(bool rss, String key) async => activeSource ?? {};
  @override
  Future<Map> runtimeSource(Map row, {bool session = true}) async => row;
  @override
  Future<ChapterContent?> cachedChapter(Map chapter) async => ChapterContent((await cachedText(chapter))!);
  @override
  Future<String?> cachedText(Map chapter) async {
    reads.add(chapter['index']);
    if (failRead) throw const FormatException('这个书源无法读取正文');
    await pending!.future;
    return edit ?? '正😀文';
  }
}

class _CachedSearchBooks extends _OnlineBooks {
  final cachedRead = Completer<void>();

  @override
  Future<String?> cachedText(Map chapter) async {
    if (chapter['index'] != 0) return super.cachedText(chapter);
    reads.add(0);
    await cachedRead.future;
    return '雪';
  }
}

Widget _reader(_Books db, {ValueChanged<Map>? style, ValueChanged<double>? size, bool chapters = false, bool select = true,
    Future<void> Function()? idleBackup, VoidCallback? onMenuHelp, VoidCallback? onGridHelp, ReaderMediaButtons? mediaButtons,
    Future<void> Function(String, bool)? saveAudio,
    Future<String?> Function(Map)? onBookSource, bool inBookshelf = true,
    Map<String, dynamic> layout = const {}, bool ink = false, ChapterSourceChange? onChapterSource}) => MaterialApp(
  home: LibraryReader(
    library: db,
    url: db.bookInfo['bookUrl'],
    inBookshelf: inBookshelf,
    onIdleBackup: idleBackup,
    onMenuHelp: onMenuHelp,
    onGridHelp: onGridHelp,
    mediaButtons: mediaButtons,
    saveAudio: saveAudio,
    recordTime: false,
    fontSize: 20,
    style: {...layout, 'seconds': 2, 'selectText': select, if (chapters) 'progressBarBehavior': 'chapter'},
    dark: false,
    ink: ink,
    onStyle: style ?? (_) {},
    onFontSize: size ?? (_) {},
    onBookSource: onBookSource,
    onChapterSource: onChapterSource,
  ),
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _menu(WidgetTester tester, String action) async {
  await _tap(tester, find.byType(ReadingPages));
  await _tap(tester, find.byTooltip(action));
}

ReadingPages _pages(WidgetTester tester) => tester.widget<ReadingPages>(find.byType(ReadingPages));

void main() {
  testWidgets('翻页重置五分钟备份计时，等待进度写完并在退出时取消', (tester) async {
    final db = _Books();
    final saved = <(int, int)>[];
    await tester.pumpWidget(_reader(db, idleBackup: () async => saved.add(db.saved.last)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 4));
    await _menu(tester, '下一章');
    await tester.pump(const Duration(minutes: 4));
    expect(saved, isEmpty);
    await tester.pump(const Duration(minutes: 1));
    expect(saved, [(1, 0)]);
    await _menu(tester, '下一章');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 6));
    expect(saved, [(1, 0)]);
  });

  testWidgets('本地书直接刷新目录并重读当前章节，不要求手选 TXT 规则', (tester) async {
    for (final ext in ['txt', 'md', 'epub', 'mobi', 'azw', 'azw3', 'umd']) {
      final db = _RefreshingBooks()..bookInfo['bookUrl'] = 'sample.$ext';
      await tester.pumpWidget(_reader(db));
      await tester.pumpAndSettle();
      expect(_pages(tester).text, '😀雪正落');
      await _menu(tester, '章节操作');
      expect(find.text('添加书签'), findsOneWidget);
      await tester.ensureVisible(find.text('更新目录'));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('更新目录'));
      expect(db.refreshes, ['a']);
      expect(_pages(tester).text, '新版正文');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    expect(canRefreshLocalToc('book.pdf'), isFalse);
  });

  testWidgets('打开本地书自动恢复空目录，重新加载可见章节', (tester) async {
    final db = _RefreshingBooks()..bookInfo['bookUrl'] = 'restored.epub'..entries.clear();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(db.refreshes, [null]);
    expect(_pages(tester).text, '新版正文');
  });

  test('Web 仅在目录为空或显式刷新时重新扫描本地书，断开连接不写库', () async {
    final db = _RefreshingBooks()..bookInfo['bookUrl'] = 'sample.umd'..entries.clear();
    final web = LibraryWeb(db, Directory('unused'));
    Future<dynamic> request(String route, [bool Function()? live]) =>
        web.handle(route, {'url': ['sample.umd']}, '', null, live ?? () => true);
    final recovered = await request('/getChapterList') as List;
    expect(recovered.single['title'], '序章');
    expect(await request('/getChapterList'), recovered);
    expect(db.refreshes, [null]);
    var calls = 0;
    await expectLater(request('/refreshToc', () => ++calls == 1), throwsFormatException);
    expect(db.refreshes, [null]);
    expect(await request('/refreshToc'), recovered);
    expect(db.refreshes, [null, 'recovered']);
  });

  testWidgets('阅读页只向已入架且保存 WebDAV 账号的书籍显示两个手动进度菜单', (tester) async {
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    for (final (shelved, saved) in [(true, false), (false, true), (true, true)]) {
      FlutterSecureStorage.setMockInitialValues({
        if (saved) 'funread.webdav': '["https://reader.example/", "ci", "secret", false]',
      });
      await tester.pumpWidget(_reader(_Books(), inBookshelf: shelved));
      await tester.pumpAndSettle();
      await _menu(tester, '章节操作');
      for (final label in ['拉取云端进度', '覆盖云端进度']) {
        expect(find.text(label), shelved && saved ? findsOneWidget : findsNothing);
      }
      if (saved && shelved) {
        await _tap(tester, find.text('拉取云端进度'));
        expect(find.textContaining('请先开启同步阅读进度'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('点击区域同步进度也遵守账号的同步开关', (tester) async {
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    FlutterSecureStorage.setMockInitialValues({
      'funread.webdav': '["https://reader.example/", "ci", "secret", false]',
    });
    await tester.pumpWidget(_reader(_Books(), layout: {'taps': [2, 2, 1, 2, 0, 20, 2, 1, 1]}));
    await tester.pumpAndSettle();
    final bounds = tester.getRect(find.byType(ReadingPages));
    await tester.tapAt(bounds.centerRight - const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('请先开启同步阅读进度'), findsOneWidget);
    expect(_pages(tester).text, '😀雪正落');
  });

  testWidgets('新账号默认同步并检查备份，取消保存不会写入账号', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    var helped = false;
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      backupHelp: () async { helped = true; },
      colors: const {'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa},
      library: _Books(), directory: Directory('unused'), settings: const {}, onSettings: (_) async {},
    )));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    expect(tester.getSize(find.byType(Switch).first).width, 46);
    await _tap(tester, find.byTooltip('帮助'));
    expect(helped, isTrue);
    for (final field in [('WebDav 服务器地址', 'https://example.org/'), ('WebDav 账号', 'reader'), ('WebDav 密码', 'secret')]) {
      await _tap(tester, find.text(field.$1));
      await tester.enterText(find.byType(TextFormField), field.$2);
      await _tap(tester, find.text('确定'));
    }
    await _tap(tester, find.byType(PopupMenuButton<String>));
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '保存账号'));
    // The page behind the confirmation runs an indeterminate progress bar.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('启动时检查新备份'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(await const FlutterSecureStorage().read(key: 'funread.webdav'), isNull);
  });

  testWidgets('本地密码不回显或供输入法学习，取消与空白确认保留原值，提交后可显式清除', (tester) async {
    const storage = FlutterSecureStorage();
    const key = 'funread.localPassword';
    const colors = {'primary': 0xff2345ab, 'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa};
    FlutterSecureStorage.setMockInitialValues({key: 'old'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => editBackupPassword(context, colors), child: const Text('设置'),
    )))));
    Future<void> tap(String label) => _tap(tester, find.text(label));
    await tap('设置');
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.obscureText, true);
    expect(field.enableIMEPersonalizedLearning, false);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'cancelled');
    await tap('取消');
    expect(await storage.read(key: key), 'old');
    await tap('设置');
    await tap('OK');
    expect(await storage.read(key: key), 'old');
    await tap('设置');
    await tester.enterText(find.byType(TextField), 'new secret');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(await storage.read(key: key), 'new secret');
    await tap('设置');
    await tap('清除密码');
    expect(await storage.read(key: key), isNull);
  });

  testWidgets('WebDav 取消编辑保留密码，确认换地址后清除密码', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'funread.webdav': '["https://old.example/", "reader", "secret", false]',
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      colors: const {'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa},
      library: _Books(), directory: Directory('unused'), settings: const {}, onSettings: (_) async {},
    )));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
    expect(find.text('secret'), findsNothing);
    expect(find.text('******'), findsOneWidget);
    await _tap(tester, find.text('WebDav 密码'));
    expect(tester.widget<TextField>(find.byType(TextField)).enableIMEPersonalizedLearning, isFalse);
    await _tap(tester, find.text('取消'));
    for (final action in ['取消', '确定']) {
      await tester.tap(find.text('WebDav 服务器地址'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'https://new.example/');
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      if (action == '取消') {
        expect(find.text('https://old.example/'), findsOneWidget);
        expect(find.text('******'), findsOneWidget);
      }
    }
    expect(find.text('https://new.example/'), findsOneWidget);
    expect(find.text('输入你的 WebDav 授权密码'), findsOneWidget);
  });

  test('only temporary audio focus loss resumes narration, once and while still connected', () {
    final calls = <String>[];
    final voice = Narration(
      onPause: () => calls.add('pause'),
      play: () => calls.add('play'),
      skip: (_) {},
      stop: () {},
    )..playing = true;
    voice.interrupt(true, AudioInterruptionType.duck);
    expect(calls, isEmpty);
    voice.interrupt(true, AudioInterruptionType.pause);
    voice.interrupt(false, AudioInterruptionType.pause);
    voice.interrupt(false, AudioInterruptionType.pause);
    expect(calls, ['pause', 'play']);
    voice.playing = true;
    voice.interrupt(true, AudioInterruptionType.pause);
    voice.pause();
    voice.interrupt(false, AudioInterruptionType.pause);
    expect(calls.last, 'pause');
    voice.playing = true;
    voice.interrupt(true, AudioInterruptionType.unknown);
    voice.interrupt(false, AudioInterruptionType.pause);
    expect(calls.where((c) => c == 'play'), hasLength(1));
    voice.close();
  });

  test(
    'an audio queue skips volume headings and restores only the selected track offset from the database',
    () async {
      final folder = await Directory.systemTemp.createTemp('funread-audio-');
      addTearDown(() => folder.delete(recursive: true));
      final db = await Library.open(folder.path, 'zh_CN');
      addTearDown(db.close);
      const origin = 'https://example.org';
      const url = 'https://example.org/book';
      await db.importSources(false, false, [
        {'bookSourceUrl': origin, 'bookSourceName': '有声', 'bookSourceType': 1},
      ]);
      final source = await db.source(false, origin);
      await db.onlineBook(
        {'origin': origin, 'bookUrl': url, 'tocUrl': 'contents', 'name': '山海', 'author': '甲'},
        [
          for (final (index, title) in ['上卷', '一', '下卷', '二'].indexed)
            {'title': title, 'url': '$origin/$index', 'volume': index.isEven, 'vip': false, 'pay': false},
        ],
        source['lastUpdateTime'],
      );
      final rows = await db.directory(url);
      await db.progress((await db.book(url))!, rows.last, 7321, DateTime.now().millisecondsSinceEpoch);
      final state = await db.reader('audio', url);
      final queue = audioQueue(rows, state, null);
      expect(queue.chapters.map((row) => row['title']), ['一', '二']);
      expect((queue.index, queue.offset), (1, 7321));
      final first = await db.reader('audio', url, active: 1);
      expect(audioQueue(rows, first, null).offset, 0);
      expect(audioQueue(rows, first, 3421).offset, 3421);
      final volume = audioQueue(rows, await db.reader('audio', url, active: 2), 88);
      expect((volume.index, volume.offset), (1, 0));
      expect(await reverseAudioToc(db, state['book'], 1, rows[1]['url'], true), 4);
      final reversed = audioQueue(await db.directory(url), await db.reader('audio', url), null);
      expect(reversed.chapters.map((row) => row['title']), ['二', '一']);
      expect(reversed.chapters.map((row) => row['index']), [0, 2]);
      expect((reversed.index, reversed.offset), (0, 7321));
      await expectLater(reverseAudioToc(db, state['book'], 1, rows[1]['url'], true), throwsFormatException);
      expect(() => audioQueue([rows.first], state, null), throwsFormatException);
      expect(
        () => audioQueue(
          [
            ...rows.take(3),
            {...rows.last, 'url': 'different'},
          ],
          state,
          null,
        ),
        throwsFormatException,
      );
    },
  );

  test('有声书按真实目录限制追读，重启保留毫秒进度，播完的末章从头开始', () async {
    final folder = await Directory.systemTemp.createTemp('funread-audio-resume-');
    addTearDown(() => folder.delete(recursive: true));
    var db = await Library.open(folder.path, 'zh_CN');
    addTearDown(() => db.close());
    const source = 'https://audio.example', url = '$source/book';
    await db.importSources(false, false, [
      {'bookSourceUrl': source, 'bookSourceName': '听书', 'bookSourceType': 1},
    ]);
    await db.onlineBook(
      {'origin': source, 'bookUrl': url, 'tocUrl': 'list', 'name': '雪', 'author': '乙'},
      [
        for (final (i, title) in ['上卷', '第一章', '下卷', '完结'].indexed)
          {'title': title, 'url': '$source/$i', 'volume': i.isEven, 'vip': false, 'pay': false},
      ],
      (await db.source(false, source))['lastUpdateTime'],
    );
    final book = (await db.book(url))!, rows = await db.directory(url);
    final now = DateTime.now(), time = now.millisecondsSinceEpoch;
    await db.progress(book, rows.last, 5234, time, audioDuration: 7800);
    await db.close();
    db = await Library.open(folder.path, 'zh_CN');
    final reopened = await db.directory(url);
    expect(reopened.last['end'], 7800);
    final playing = audioQueue(reopened, await db.reader('audio', url), null);
    expect((playing.index, playing.offset), (1, 5234));
    await db.progress(book, reopened.last, 7800, time + 1);
    await db.close();
    db = await Library.open(folder.path, 'zh_CN');
    final saved = await db.reader('audio', url);
    final finished = audioQueue(await db.directory(url), saved, null);
    expect((finished.index, finished.offset), (1, 0));
    expect(audioQueue(reopened, saved, 1234).offset, 1234);
    await db.bookSimulation(saved['book'], 0, 2, true, now);
    final limited = await db.reader('audio', url);
    expect((limited['visible'], limited['index'], limited['position']), (2, 1, 0));
    final queue = audioQueue(reopened, limited, null);
    expect(queue.chapters.map((row) => row['title']), ['第一章']);
    expect((queue.index, queue.offset), (0, 0));
    expect(audioSequence(0, queue.index, queue.chapters.length, 0).last, -1);
    for (final mode in [1, 2, 3]) {
      expect(audioSequence(mode, queue.index, queue.chapters.length, 0).last, 0);
    }
    await db.bookSimulation(limited['book'], 0, 1, true, now);
    final headerOnly = await db.reader('audio', url);
    expect(() => audioQueue(reopened, headerOnly, null), throwsFormatException);
    await db.bookSimulation(headerOnly['book'], 0, 1, true, now.add(const Duration(days: 3)));
    final hidden = await db.reader('audio', url);
    expect(hidden['visible'], 0);
    expect(() => audioQueue(reopened, hidden, null), throwsFormatException);
  });

  testWidgets('选字后直接全文搜索，替换仅限本书并按普通文字预填，长按菜单切换朗读范围', (tester) async {
    final db = _Books(), updates = <Map>[];
    String? copied;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(_reader(db, style: updates.add, layout: const {'expandTextMenu': true}));
    await tester.pumpAndSettle();
    expect(_pages(tester).expandTextMenu, isTrue);
    _pages(tester).onSelection(ReaderSelection.copy, 0, '😀雪');
    await tester.pumpAndSettle();
    expect(copied, '😀雪');
    _pages(tester).onSelection(ReaderSelection.search, 2, '雪');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '雪');
    expect(find.text('找到 3 处'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _pages(tester).onSelection(ReaderSelection.replace, 0, '　😀雪.\n　正落');
    await tester.pumpAndSettle();
    expect(find.text('编辑替换规则'), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).map((field) => field.controller!.text);
    expect(fields.elementAt(2), '😀雪.\n正落');
    expect(fields.elementAt(4), '山海');
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (final mode in [1, 0]) {
      _pages(tester).onSelectionHold!();
      await tester.pumpAndSettle();
      expect(updates.last['contentSelectSpeakMod'], mode);
    }
  });

  testWidgets('full text search highlights the selected hit and restores its original UTF-16 offset', (
    tester,
  ) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(db.saved.single, (0, 0));
    await _menu(tester, '搜索正文与离线管理');
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('找到 3 处'), findsOneWidget);
    await _tap(tester, find.text('第一章'));
    expect(db.saved.last, (0, 2));
    expect(_pages(tester).highlight, const TextRange(start: 2, end: 3));
    final span = tester.widget<Text>(find.text(db.bodies.first)).textSpan! as TextSpan;
    expect(span.toPlainText(), db.bodies.first);
    expect(span.children![1].toPlainText(), '雪');
    expect(span.children![1].style!.backgroundColor, isNotNull);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.keyboard_arrow_up)).onPressed, isNull);
    await _tap(tester, find.byTooltip('下一处'));
    expect(db.saved.last, (1, 3));
    await _tap(tester, find.byTooltip('下一处'));
    expect(db.saved.last, (1, 8));
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.keyboard_arrow_down)).onPressed,
      isNull,
    );
    await _tap(tester, find.byTooltip('上一处'));
    expect(db.saved.last, (1, 3));
    await _tap(tester, find.byTooltip('关闭搜索'));
    expect(_pages(tester).highlight, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).text, db.bodies[1]);
    expect(db.saved.last, (1, 3));
  });

  testWidgets('墨水屏下全文搜索为章节名和关键词加下划线，当前章节的摘要加粗', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db, ink: true));
    await tester.pumpAndSettle();
    _pages(tester).onSelection(ReaderSelection.search, 2, '雪');
    await tester.pumpAndSettle();
    final entries = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(entries, hasLength(3));
    for (final entry in entries) {
      final title = entry.title as Text, excerpt = entry.subtitle as Text;
      expect(title.style!.decoration, TextDecoration.underline);
      expect(excerpt.style?.fontWeight, title.data == '第一章' ? FontWeight.bold : null);
      final keyword = (excerpt.textSpan! as TextSpan).children![1];
      expect(keyword.toPlainText(), '雪');
      expect(keyword.style!.decoration, TextDecoration.underline);
      expect(keyword.style!.color, isNull);
    }
  });

  testWidgets('全文搜索后返回询问是否恢复原位置，选择否保留命中位置', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '搜索正文与离线管理');
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('第一章'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('是否恢复到跳转前的阅读进度？'), findsOneWidget);
    await _tap(tester, find.text('否'));
    expect(_pages(tester).highlight, isNull);
    expect(db.saved.last, (0, 2));
  });

  testWidgets('搜索默认看原文，退出恢复正文净化，开关单独生效并能返回上次选中的结果', (tester) async {
    final db = _SearchBooks();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).text, '😀霜正落');
    await _menu(tester, '搜索正文与离线管理');
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('找到 3 处'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ListTile, '第一章'));
    expect(_pages(tester).text, '😀雪正落');
    expect(_pages(tester).highlight, const TextRange(start: 2, end: 3));
    await _tap(tester, find.byTooltip('关闭搜索'));
    expect(_pages(tester).text, '😀霜正落');
    await _menu(tester, '搜索正文与离线管理');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '雪');
    await _tap(tester, find.byTooltip('搜索选项'));
    expect(find.text('使用替换'), findsOneWidget);
    await _tap(tester, find.byType(CheckedPopupMenuItem<void>));
    await tester.enterText(find.byType(TextField), '霜');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('找到 3 处'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ListTile, '第一章'));
    await _tap(tester, find.byTooltip('下一处'));
    expect(_pages(tester).text, '山中有霜，海上有霜');
    await _tap(tester, find.byTooltip('搜索结果'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '霜');
    final selected = tester.widgetList<ListTile>(find.byType(ListTile)).where((row) => row.selected).single;
    expect((selected.title as Text).data, '第二章');
  });

  testWidgets('启用搜索替换后，结果行保留转换章名，正文片段和阅读页命中净化标题', (tester) async {
    final db = _Books();
    db.entries.first.addAll({'rawTitle': '第一章 书', 'convertedTitle': '第一章 書', 'title': '第一章 书页'});
    await tester.pumpWidget(_reader(db, layout: const {'converter': 2}));
    await tester.pumpAndSettle();
    await _menu(tester, '搜索正文与离线管理');
    await _tap(tester, find.byTooltip('搜索选项'));
    await _tap(tester, find.byType(CheckedPopupMenuItem<void>));
    await tester.enterText(find.byType(TextField), '书页');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('找到 1 处'), findsOneWidget);
    final row = find.widgetWithText(ListTile, '第一章 書');
    final excerpt = tester.widget<ListTile>(row).subtitle! as Text;
    expect(excerpt.textSpan!.toPlainText(), startsWith('第一章 书页'));
    await _tap(tester, row);
    expect(_pages(tester).heading, isNotNull);
    expect(find.byTooltip('关闭搜索'), findsOneWidget);
  });

  testWidgets('正文不含章节名时也能搜索并高亮页首标题，关闭还原隐藏标题设置', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db, layout: const {'titleMode': 2}));
    await tester.pumpAndSettle();
    expect(_pages(tester).heading, isNull);
    await _menu(tester, '搜索正文与离线管理');
    await tester.enterText(find.byType(TextField), '二章');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(ListTile, '第二章'));
    expect(db.saved.last, (1, 0));
    expect(_pages(tester).highlight, isNull);
    final span = tester.widget<RichText>(find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == '第二章' && w.text is TextSpan &&
            (w.text as TextSpan).children?.length == 3)).text as TextSpan;
    expect(span.children![1].toPlainText(), '二章');
    expect(span.children![1].style!.backgroundColor, isNotNull);
    await _tap(tester, find.byTooltip('关闭搜索'));
    expect(_pages(tester).heading, isNull);
  });

  testWidgets('离线搜索加载其他章节期间可直接点选，迟到的命中不会改变当前页', (tester) async {
    final db = _SearchBooks()..waitForOtherChapters = Completer<void>();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '搜索正文与离线管理');
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('停止'), findsOneWidget);
    expect(find.text('找到 1 处'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ListTile, '第一章'));
    db.waitForOtherChapters!.complete();
    await tester.pumpAndSettle();
    expect(find.descendant(
      of: find.ancestor(of: find.byTooltip('下一处'), matching: find.byType(Row)),
      matching: find.text('1 / 1'),
    ), findsOneWidget);
    expect(_pages(tester).highlight, const TextRange(start: 2, end: 3));
  });

  testWidgets('320dp 放大文字下，全文搜索不截断第一千条后的结果，末条可直接定位并返回', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = _Books();
    db.bodies.first = '雪' * 1001;
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    _pages(tester).onSelection(ReaderSelection.search, 0, '雪');
    await tester.pumpAndSettle();
    expect(find.text('找到 1003 处'), findsOneWidget);
    await _tap(tester, find.byTooltip('末条结果'));
    await _tap(tester, find.widgetWithText(ListTile, '第二章').last);
    expect(db.saved.last, (1, 8));
    expect(find.text('1003 / 1003'), findsOneWidget);
    await _tap(tester, find.byTooltip('搜索结果'));
    final selected = find.byWidgetPredicate((w) => w is ListTile && w.selected);
    expect(selected.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大行距下标题与正文之间仍保留可调的下距', (tester) async {
    Future<double> header(int gap) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_reader(_Books(), layout: {'lines': 25, 'titleBottomSpacing': gap}));
      await tester.pumpAndSettle();
      return (_pages(tester).heading! as SizedBox).height!;
    }
    final minimum = await header(0);
    expect(minimum, greaterThan(0));
    expect(await header(10), closeTo(minimum + 10, .001));
    expect(await header(100), greaterThan(minimum));
  });

  testWidgets('chapter heading is separate from selectable book text and is not duplicated', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).heading, isNotNull);
    expect(_pages(tester).text, db.bodies.first);
    expect(db.saved.last, (0, 0));
    await tester.pumpWidget(const SizedBox.shrink());
    db.bodies.first = '第一章\n正文';
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).heading, isNull);
    expect(_pages(tester).text, db.bodies.first);
  });

  // AudioService retains a process-wide session bound to the first widget
  // test clock. Exercise all playback paths with that same live session.
  Future<void> checkSpeechSync(_ReaderSpeech voice) async {
    final tester = voice.tester;
    final account = _SpeechAccount();
    FlutterSecureStorage.setMockInitialValues(account);
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    for (final shelved in [true, false]) {
      final db = _SpeechBooks()..bodies.first = '第一段\n第二段';
      await tester.pumpWidget(_reader(db, mediaButtons: voice.buttons, inBookshelf: shelved));
      await tester.pumpAndSettle();
      await voice.play();
      await voice.waitForSpeech();
      account.checks = 0;
      db.committing = Completer<void>();
      await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
      await voice.pause();
      expect(db.saved.last, (0, 0));
      expect(account.checks, 0);
      db.committing!.complete();
      await tester.pumpAndSettle();
      expect(db.saved.last, (0, 4));
      await voice.pause();
      expect(account.checks, shelved ? 1 : 0);
      db.committing = Completer<void>();
      await voice.play();
      await voice.pause();
      await voice.play();
      db.committing!.complete();
      await tester.pumpAndSettle();
      expect(account.checks, shelved ? 1 : 0);
      await voice.key(LogicalKeyboardKey.mediaStop, PhysicalKeyboardKey.mediaStop);
      await voice.key(LogicalKeyboardKey.mediaStop, PhysicalKeyboardKey.mediaStop);
      await voice.event('onError', 'late error');
      await tester.pumpWidget(const SizedBox.shrink());
      expect(account.checks, shelved ? 2 : 0);
    }
  }

  testWidgets('系统朗读处理播放暂停、段落和章节键、跨页进度和单段错误，停止后忽略迟到事件，朗读暂停和停止仅同步当前书架进度', (tester) async {
    final voice = _ReaderSpeech(tester);
    final db = _SpeechBooks()..bodies.first = '第一段\n第二段';
    await tester.pumpWidget(_reader(db, mediaButtons: voice.buttons));
    await tester.pumpAndSettle();
    await voice.play();
    await voice.waitForSpeech();
    expect(voice.spoken, ['第一段']);
    await tester.pumpAndSettle();
    expect(_pages(tester).highlight, const TextRange(start: 0, end: 3));
    expect(_pages(tester).highlightStyle!.color, _pages(tester).accent);
    await voice.play();
    expect(voice.active, isNotNull);
    expect(voice.spoken, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
    expect(voice.spoken, ['第一段', '第二段']);
    expect(db.saved.last, (0, 4));
    await voice.pause();
    await voice.pause();
    expect(voice.active, isNull);
    await voice.play();
    expect(voice.spoken, ['第一段', '第二段', '第二段']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_pages(tester).highlight, const TextRange(start: 4, end: 7));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReadingPages), findsOneWidget);
    expect(voice.active, isNull);
    expect(_pages(tester).highlight, isNull);
    await voice.play();
    expect(voice.active, isNotNull);
    voice.buttons.configure({});
    await voice.key(LogicalKeyboardKey.mediaStop, PhysicalKeyboardKey.mediaStop);
    expect(voice.active, isNull);
    await voice.play();
    expect(voice.active, isNull);
    expect(voice.spoken, hasLength(4));
    await tester.pumpWidget(const SizedBox.shrink());

    // Reuse the process-wide audio session with a new book and key preference.
    voice.buttons.configure({'readAloudByMediaButton': true});
    voice.spoken.clear();
    final chapters = _SpeechBooks()..bodies.first = '开头\n下一段';
    final styles = <Map>[];
    await tester.pumpWidget(_reader(chapters, mediaButtons: voice.buttons, style: styles.add,
        layout: const {'mediaButtonPerNext': true}));
    await tester.pumpAndSettle();
    await voice.key(LogicalKeyboardKey.mediaPlayPause, PhysicalKeyboardKey.mediaPlayPause);
    await voice.waitForSpeech();
    expect(voice.spoken, hasLength(1));
    expect(voice.spoken.last, '开头');
    await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
    expect(voice.spoken.last, chapters.bodies[1]);
    expect(chapters.saved.last, (1, 0));
    await voice.key(LogicalKeyboardKey.mediaTrackPrevious, PhysicalKeyboardKey.mediaTrackPrevious);
    expect(voice.spoken.last, '开头');
    expect(chapters.saved.last, (0, 0));
    await voice.key(LogicalKeyboardKey.mediaPlayPause, PhysicalKeyboardKey.mediaPlayPause);
    expect(voice.active, isNull);
    // The panel is available even when paused. Chapter controls retain pause,
    // and paragraph controls ignore the hardware key mode.
    await _tap(tester, find.byType(ReadingPages));
    expect(find.byType(NarrationPanel), findsOneWidget);
    expect(find.byTooltip('播放'), findsOneWidget);
    await _tap(tester, find.text('下一章'));
    expect(chapters.saved.last, (1, 0));
    expect(voice.active, isNull);
    await _tap(tester, find.text('上一章'));
    expect(chapters.saved.last, (0, 0));
    await _tap(tester, find.text('0 分钟'));
    expect(find.text('设定时间'), findsOneWidget);
    await _tap(tester, find.text('90 分钟'));
    expect(styles, isEmpty);
    expect(find.text('90 分钟'), findsOneWidget);
    await _tap(tester, find.byTooltip('定时'));
    expect(styles.single['ttsTimer'], 90);
    await _tap(tester, find.byType(Switch));
    await _tap(tester, find.byTooltip('语速加'));
    expect(styles.last['ttsFollowSys'], isFalse);
    expect(styles.last['ttsSpeechRate'], 6);
    expect(voice.active, isNull);
    await _tap(tester, find.byTooltip('播放'));
    expect(voice.rates.last, 0.55);
    await _tap(tester, find.byTooltip('下一句'));
    expect(voice.spoken.last, '下一段');
    expect(chapters.saved.last, (0, 3));
    await _tap(tester, find.byTooltip('上一句'));
    expect(voice.spoken.last, '开头');
    await _tap(tester, find.byType(Switch));
    expect(voice.engines, ['system.tts']);
    expect(styles.last['ttsFollowSys'], isTrue);
    expect(voice.active, isNotNull);
    final currentSpeech = voice.active;
    await _tap(tester, find.text('设置'));
    await _tap(tester, find.text('系统媒体控件兼容性更改'));
    expect(styles.last['systemMediaControlCompatibilityChange'], isTrue);
    expect(voice.active, same(currentSpeech));
    await _tap(tester, find.text('媒体按钮•上一首|下一首'));
    expect(voice.active, same(currentSpeech));
    await _tap(tester, find.text('按页分段朗读'));
    expect(voice.active, isNotNull);
    expect(voice.active, isNot(same(currentSpeech)));
    expect(voice.spoken.last, '开头');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('暂停'));
    expect(voice.active, isNull);
    await _tap(tester, find.text('设置'));
    await _tap(tester, find.text('流式播放音频'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(voice.active, isNull);
    expect(find.byType(NarrationPanel), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(NarrationPanel), findsNothing);
    expect(find.byType(ReadingPages), findsOneWidget);
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.text('主菜单'));
    await _tap(tester, find.byTooltip('朗读'));
    expect(voice.active, isNotNull);
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.byTooltip('停止'));
    expect(find.byType(NarrationPanel), findsNothing);
    expect(voice.active, isNull);
    await tester.pumpWidget(const SizedBox.shrink());

    voice.spoken.clear();
    final paragraph = '清晨窗外细雨' * 500;
    final longBook = _SpeechBooks()..bodies.first = '$paragraph\n下一段';
    await tester.pumpWidget(_reader(longBook, mediaButtons: voice.buttons, ink: true));
    await tester.pumpAndSettle();
    await voice.play();
    await voice.waitForSpeech();
    expect(voice.spoken, [paragraph]);
    final next = _pages(tester).starts[1];
    Future<void> progress(String text, int start) => voice.event('onProgress', {
      'text': text, 'start': '$start', 'end': '${start + 1}', 'word': '清',
    });
    await progress('上一段', next + 1);
    await progress(paragraph, paragraph.length);
    await progress(paragraph, next);
    expect(_pages(tester).page, 0);
    await progress(paragraph, next + 1);
    expect(_pages(tester).page, 1);
    expect(_pages(tester).highlight, TextRange(start: next, end: _pages(tester).starts[2]));
    expect(_pages(tester).highlightStyle!.decoration, TextDecoration.underline);
    expect(longBook.saved.last, (0, next));
    await progress(paragraph, 2);
    expect(_pages(tester).page, 1);
    await voice.event('onError', 'Error from TextToSpeech (speak) - 3');
    expect(voice.spoken, [paragraph, '下一段']);
    expect(longBook.saved.last, (0, paragraph.length + 1));
    expect(_pages(tester).highlight!.textInside(_pages(tester).text), '下一段');
    await voice.key(LogicalKeyboardKey.mediaStop, PhysicalKeyboardKey.mediaStop);
    final saved = List.of(longBook.saved);
    await progress(paragraph, next + 1);
    await voice.event('onError', 'late error');
    expect(longBook.saved, saved);
    expect(voice.active, isNull);
    await tester.pumpWidget(const SizedBox.shrink());

    final host = ReaderPlayback();
    final shelf = _SpeechBooks()
      ..bodies.first = '离开阅读器\n继续朗读'
      ..bodies[1] = paragraph;
    final routes = GlobalKey<NavigatorState>();
    addTearDown(host.dispose);
    Future<void> open() async {
      host.show();
      unawaited(routes.currentState!.push(MaterialPageRoute<void>(builder: (_) => host.view(LibraryReader(
        library: shelf, url: shelf.bookInfo['bookUrl'], mediaButtons: voice.buttons, playback: host,
        recordTime: true, fontSize: 20, style: const {}, onStyle: (_) {}, onFontSize: (_) {}, dark: false,
      )))));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(MaterialApp(navigatorKey: routes, home: const Scaffold(body: Text('书架'))));
    await open();
    await voice.play();
    await voice.waitForSpeech();
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.text('后台'));
    expect(host.backgroundUrl, shelf.bookInfo['bookUrl']);
    expect(find.text('书架'), findsOneWidget);
    expect(find.byType(ReadingPages, skipOffstage: false), findsNothing);
    expect(voice.active, isNotNull);
    final hidden = List.of(shelf.saved);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(shelf.saved, hidden);
    await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
    expect(voice.spoken.last, '继续朗读');
    expect(shelf.saved.last, (0, 6));
    final speaking = voice.active;
    final before = List.of(shelf.saved);
    await open();
    expect(host.backgroundUrl, isNull);
    expect(voice.active, same(speaking));
    expect(shelf.saved, before);
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.text('后台'));
    // A chapter can load with no foreground layout pass. The new page starts
    // must include its heading, and the first range must persist immediately.
    await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
    expect(voice.spoken.last, paragraph);
    expect(shelf.saved.last, (1, 0));
    await progress(paragraph, paragraph.length ~/ 2);
    expect(shelf.saved.last.$1, 1);
    expect(shelf.saved.last.$2, greaterThan(0));
    final current = shelf.saved.last;
    await open();
    final page = _pages(tester);
    expect(page.page, greaterThan(0));
    expect(current, (1, page.starts[page.page]));
    expect(page.highlight!.start, current.$2);
    expect(shelf.saved.last, current);
    final account = _SpeechAccount();
    FlutterSecureStorage.setMockInitialValues(account);
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.text('后台'));
    await voice.pause();
    expect(account.checks, 1);
    shelf.committing = Completer<void>();
    await voice.play();
    await voice.key(LogicalKeyboardKey.mediaStop, PhysicalKeyboardKey.mediaStop);
    expect(host.backgroundUrl, isNull);
    expect(voice.active, isNull);
    expect(find.byType(LibraryReader, skipOffstage: false), findsNothing);
    expect(account.checks, 1);
    shelf.committing!.complete();
    await tester.pumpAndSettle();
    expect(account.checks, 2);
    await open();
    await voice.play();
    await voice.waitForSpeech();
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.text('后台'));
    shelf.committing = Completer<void>();
    await voice.key(LogicalKeyboardKey.mediaTrackNext, PhysicalKeyboardKey.mediaTrackNext);
    final checks = account.checks;
    final stopping = host.stop();
    host.show();
    shelf.committing!.complete();
    await stopping;
    await tester.pumpAndSettle();
    expect(account.checks, checks);
    expect(host.backgroundUrl, isNull);
    expect(voice.active, isNull);
    expect(find.byType(LibraryReader, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await checkSpeechSync(voice);
  });

  testWidgets('restoring a speech rule never grants consent to transmit book text', (tester) async {
    final db = _Books();
    db.bookInfo['readConfig'] = '{"ttsEngine":"123"}';
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    for (var i = 0; i < 2; i++) {
      await _tap(tester, find.byTooltip('朗读'));
      expect(find.textContaining('受限语音'), findsOneWidget);
      await _tap(tester, find.text('取消'));
      expect(find.byTooltip('停止朗读'), findsNothing);
      expect(find.byTooltip('朗读'), findsOneWidget);
    }
  });

  testWidgets('朗读设置显示本书的引擎，进入选择页不会提前授权或发送正文', (tester) async {
    final db = _Books();
    db.bookInfo['readConfig'] = '{"ttsEngine":"123"}';
    const channel = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'getVoices' || call.method == 'getEngines' ? [] : 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    await tester.longPress(find.byTooltip('朗读'));
    await tester.pumpAndSettle();
    expect(find.byType(NarrationPanel), findsOneWidget);
    expect(calls, isEmpty);
    await _tap(tester, find.text('设置'));
    expect(find.text('朗读设置'), findsOneWidget);
    expect(find.text('受限语音'), findsOneWidget);
    expect(calls, isEmpty);
    await _tap(tester, find.text('朗读引擎'));
    final picker = find.byType(SpeechEnginePicker);
    Finder option(String name) => find.descendant(of: picker, matching: find.text(name));
    expect(option('系统默认'), findsOneWidget);
    expect(option('SYS'), findsOneWidget);
    expect(option('书'), findsOneWidget);
    expect(option('全局'), findsOneWidget);
    expect(tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue, '123');
    expect(calls, ['getVoices', 'getEngines']);
    await _tap(tester, option('系统默认'));
    await _tap(tester, option('受限语音'));
    expect(find.textContaining('确认信任此规则和服务'), findsNothing);
    await _tap(tester, option('书'));
    expect(find.textContaining('确认信任此规则和服务'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(calls, ['getVoices', 'getEngines']);
    expect(find.text('朗读设置'), findsOneWidget);
    expect(db.bookInfo['readConfig'], '{"ttsEngine":"123"}');
    expect(find.byTooltip('停止朗读'), findsNothing);
  });

  testWidgets('localized reader menu and grid keep the same action indexes', (tester) async {
    await tester.pumpWidget(AppLabels(
      labels: const {'chapter_list': 'Chapters', 'bookmark_add': 'Add bookmark', 'set_charset': 'Encoding'},
      child: _reader(_Books()),
    ));
    await tester.pumpAndSettle();
    final actions = localizedTaps(tester.element(find.byType(ReadingPages)));
    expect(actions[6], 'Add bookmark');
    expect(actions[11], 'Chapters');
    expect(actions[15], isEmpty);
    await _tap(tester, find.byType(ReadingPages));
    expect(find.byTooltip('Chapters'), findsOneWidget);
    expect(find.byTooltip('Encoding'), findsOneWidget);
    expect(find.byTooltip('Add bookmark'), findsNothing);
    await _tap(tester, find.byTooltip('章节操作'));
    expect(find.text('Add bookmark'), findsOneWidget);
  });

  testWidgets('per-book Android animation overrides global mode', (tester) async {
    final db = _Books();
    db.bookInfo['readConfig'] = '{"pageAnim":2}';
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).mode, 3);
    await _menu(tester, '界面');
    await _tap(tester, find.text('覆盖'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(db.bookInfo['readConfig'], isNull);
    expect(_pages(tester).mode, 5);
  });

  testWidgets('窄屏阅读菜单保留章节行高度和四等分工具栏，亮度条避开快捷按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_reader(_Books()));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    expect(tester.getSize(find.byType(AppBar)).height, 56 + 22);
    for (final (i, label) in ['目录', '朗读', '界面', '设置'].indexed) {
      expect(tester.getCenter(find.text(label)).dx, 40 + 80 * i);
    }
    final search = tester.getRect(find.byType(FloatingActionButton).first);
    expect(search.left, 32);
    expect(search.width, 40);
    expect(search.bottom, 640 - 106 - 16);
    // In Material 3 the tooltip covers the 40dp ink layer inside the 44dp button.
    final brightness = tester.getRect(find.ancestor(
        of: find.byTooltip('亮度条移到右侧'), matching: find.byType(IconButton)));
    expect(brightness.size, const Size.square(44));
    expect(brightness.bottom, search.top - 16);
  });

  testWidgets('阅读栏显示书源和脱敏地址，长按只保存明确选择，购买先确认且仅未购章节可见', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete());
    const base = 'http://10.0.2.2:8000';
    db.bookInfo['origin'] = base;
    db.entries.first.addAll({'url': '$base/one?token=private,{"headers":{"X-Secret":"secret"}}', 'isVip': 1});
    db.activeSource = {'bookSourceName': '中文书库', 'bookSourceUrl': base, 'loginUrl': '/login'};
    final styles = <Map>[];
    await tester.pumpWidget(_reader(db, style: styles.add));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    expect(find.textContaining('private'), findsNothing);
    expect(find.textContaining('X-Secret'), findsNothing);
    for (final accept in [null, true, false]) {
      await tester.longPress(find.text('$base/one'));
      await tester.pumpAndSettle();
      expect(find.text('是否使用外部浏览器打开？'), findsOneWidget);
      if (accept == null) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(styles, isEmpty);
      } else {
        await _tap(tester, find.text(accept ? '确定' : '否'));
        expect(readingSettings(styles.last)['readUrlInBrowser'], accept);
      }
    }
    await _tap(tester, find.text('中文书库'));
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('编辑书源'), findsOneWidget);
    await _tap(tester, find.text('购买'));
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('第一章')), findsOneWidget);
    await _tap(tester, find.text('否'));
    expect(find.byType(SnackBar), findsNothing);
    await _tap(tester, find.text('中文书库'));
    await _tap(tester, find.text('购买'));
    db.entries.first['isPay'] = 1;
    await _tap(tester, find.text('是'));
    expect(find.textContaining('购买状态已变更'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('中文书库'));
    expect(find.text('购买'), findsNothing);
    await _tap(tester, find.text('禁用书源'));
    expect(db.disabled, [base]);
    expect(db.edit, isNull);
  });

  testWidgets('点书名先保存进度，详情换源后跳转到指定章节，删除后离开阅读页', (tester) async {
    final db = _Books();
    var deleted = false;
    final reader = LibraryReader(
      library: db, url: 'sample.txt', recordTime: false, fontSize: 20, style: const {},
      dark: false, onStyle: (_) {}, onFontSize: (_) {},
      onInfo: () async {
        if (deleted) return null;
        expect(db.saved.last, (0, 0));
        db.bookInfo['name'] = '新书名';
        return (url: 'new.txt', jump: (1, 0));
      },
    );
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Material(
      child: TextButton(onPressed: () => Navigator.push<void>(context,
        MaterialPageRoute(builder: (_) => reader)), child: const Text('从书架打开')),
    ))));
    await _tap(tester, find.text('从书架打开'));
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.descendant(of: find.byType(AppBar), matching: find.text('山海')));
    expect(_pages(tester).text, db.bodies[1]);
    expect(db.saved.last, (1, 0));
    deleted = true;
    await _tap(tester, find.byType(ReadingPages));
    await _tap(tester, find.descendant(of: find.byType(AppBar), matching: find.text('新书名')));
    expect(find.byType(ReadingPages), findsNothing);
    expect(find.text('从书架打开'), findsOneWidget);
  });

  testWidgets('重置本地编辑后恢复原文，关闭编辑器仍可操作阅读菜单', (tester) async {
    final db = _OnlineBooks()..edit = '已修改';
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    expect(_pages(tester).text, '已修改');
    await _menu(tester, '章节操作');
    await _tap(tester, find.text('编辑内容'));
    await _tap(tester, find.byTooltip('更多'));
    await _tap(tester, find.text('重置'));
    await _tap(tester, find.text('恢复'));
    expect(db.edit, isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, db.bodies.first);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip('章节操作'), findsOneWidget);
    expect(_pages(tester).text, db.bodies.first);
  });

  testWidgets('reversing a network chapter previews code points and waits for save', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete());
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '章节操作');
    await _tap(tester, find.text('反转本章正文'));
    expect(db.edit, isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '文😀正');
    await _tap(tester, find.byTooltip('保存'));
    expect(db.edit, '文😀正');
    expect(_pages(tester).text, '文😀正');
  });

  testWidgets('备份恢复后没有目录，书源已删除时可在原页重试和换源', (tester) async {
    final db = _Books()..entries.clear();
    db.bookInfo['origin'] = '失效书源';
    await tester.pumpWidget(_reader(db, onBookSource: (_) async {
      db.bookInfo['origin'] = 'loc_book';
      db.entries.add({'title': '新目录', 'index': 0, 'url': 'a'});
      return 'new';
    }));
    await tester.pumpAndSettle();
    expect(find.textContaining('来源已删除'), findsOneWidget);
    await _tap(tester, find.text('重试'));
    expect(find.textContaining('来源已删除'), findsOneWidget);
    await _tap(tester, find.text('换源'));
    expect(_pages(tester).text, db.bodies.first);
  });

  testWidgets('正文失败仍可换源，普通点击切换整书，长按才选择单章', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete())..failRead = true;
    db.bookInfo['origin'] = 'remote';
    final switches = <String>[];
    await tester.pumpWidget(_reader(db, onBookSource: (book) async {
      switches.add(book['bookUrl']);
      db.failRead = false;
      db.bookInfo['bookUrl'] = '替代${switches.length}';
      return db.bookInfo['bookUrl'];
    }, onChapterSource: (book, _) async => (url: book['bookUrl'] as String, content: '单章')));
    await tester.pumpAndSettle();
    expect(find.textContaining('这个书源无法读取正文'), findsOneWidget);
    await _tap(tester, find.text('换源'));
    expect(_pages(tester).text, '正😀文');
    await _menu(tester, '换源');
    expect(switches, ['sample.txt', '替代1']);
    expect(db.edit, isNull);
    await _tap(tester, find.byType(ReadingPages));
    await tester.longPress(find.byTooltip('换源'));
    await tester.pumpAndSettle();
    expect(find.text('整书换源'), findsOneWidget);
    await _tap(tester, find.text('单章换源'));
    expect(_pages(tester).text, '单章');
    expect(switches, hasLength(2));
  });

  testWidgets('单章弹窗删除当前源后重新打开替代书籍，不写入章节编辑', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete());
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(_reader(db, onChapterSource: (book, row) async {
      expect(book['durChapterTitle'], row['title']);
      expect(db.saved.last.$1, row['index']);
      db.bookInfo.addAll({'origin': 'loc_book', 'bookUrl': 'new.txt'});
      return (url: 'new.txt', content: null);
    }));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    await tester.longPress(find.byTooltip('换源'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('单章换源'));
    expect(db.edit, isNull);
    expect(_pages(tester).text, db.bodies.first);
  });

  testWidgets('单章换源直接显示选中正文，再次换源时可保留本地修改', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete());
    db.bookInfo['origin'] = 'remote';
    Future<void> switchChapter() async {
      await _tap(tester, find.byType(ReadingPages));
      expect(find.byTooltip('刷新'), findsOneWidget);
      expect(find.byTooltip('离线缓存'), findsOneWidget);
      await tester.longPress(find.byTooltip('换源'));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('单章换源'));
    }
    var result = '渡口';
    await tester.pumpWidget(_reader(db, onChapterSource: (book, _) async =>
        (url: book['bookUrl'] as String, content: result)));
    await tester.pumpAndSettle();
    await switchChapter();
    expect(db.edit, '渡口');
    expect(_pages(tester).text, '渡口');
    result = '归来';
    await switchChapter();
    await _tap(tester, find.text('否'));
    expect(db.edit, '渡口');
    expect(_pages(tester).text, '渡口');
    await switchChapter();
    await _tap(tester, find.text('是'));
    expect(db.edit, '归来');
    expect(_pages(tester).text, '归来');
  });

  testWidgets('设置编码按前缀忽略大小写筛选，选中后确认才重建目录并保留当前章节', (tester) async {
    final db = _Books()..bookInfo['charset'] = 'UTF-8';
    db.saved.add((1, 0));
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '设置编码');
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, 'UTF-8');
    expect(tester.widget<TextField>(field).style?.fontSize, 18);
    await tester.enterText(field, '16');
    await tester.pumpAndSettle();
    expect(find.text('UTF-16'), findsNothing);
    expect(find.text('UTF-16LE'), findsNothing);
    await tester.enterText(field, 'uTf-16');
    await tester.pumpAndSettle();
    expect(find.text('UTF-16'), findsOneWidget);
    expect(find.text('UTF-8'), findsNothing);
    await _tap(tester, find.text('UTF-16LE'));
    expect(tester.widget<TextField>(field).controller!.text, 'UTF-16LE');
    expect(db.bookInfo['charset'], 'UTF-8');
    await _tap(tester, find.text('确定'));
    expect(db.bookInfo['charset'], 'UTF-16LE');
    expect(_pages(tester).text, db.bodies[1]);
  });

  testWidgets('小屏弹出键盘后可以点击编码候选和确认，取消后不退出阅读菜单', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '设置编码');
    await _tap(tester, find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 259);
    await tester.pumpAndSettle();
    final first = find.text('UTF-8');
    expect(tester.getBottomRight(first).dy, lessThan(381));
    await _tap(tester, first.hitTestable());
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'UTF-8');
    expect(find.text('确定').hitTestable(), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(find.byTooltip('设置编码'), findsOneWidget);
    expect(db.bookInfo['charset'], isNull);
  });

  testWidgets('小屏分卷导出弹出键盘后，章节范围仍在操作栏上方', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    final db = _OnlineBooks();
    await tester.pumpWidget(MaterialApp(home: OfflineBook(library: db, book: db.bookInfo)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('EPUB 分卷'));
    final range = find.byType(TextFormField).last;
    await _tap(tester, range);
    tester.view.viewInsets = const FakeViewPadding(bottom: 259);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(range).dy, lessThanOrEqualTo(tester.getTopLeft(find.widgetWithText(TextButton, '确定')).dy));
    expect(range.hitTestable(), findsOneWidget);
  });

  testWidgets('interrupted downloads restore the chapter range without starting a request', (tester) async {
    final db = _OnlineBooks()..range = ['b', 'b']..pending = (Completer<void>()..complete());
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(MaterialApp(home: OfflineBook(library: db, book: db.bookInfo)));
    await tester.pumpAndSettle();
    expect(find.textContaining('范围 2 – 2'), findsOneWidget);
    expect(db.reads, isEmpty);
    await _tap(tester, find.text('下载缺失'));
    await tester.pumpAndSettle();
    expect(db.reads, [1]);
    expect(db.range, ['b', 'b']);
  });

  testWidgets('下载缺失会重新检查已缓存正文但插图未下载的章节', (tester) async {
    final db = _OnlineBooks()..pending = (Completer<void>()..complete())..pictures.add(0);
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(MaterialApp(home: OfflineBook(library: db, book: db.bookInfo)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('下载缺失'));
    expect(db.reads, [0, 1, 2]);
    expect(find.textContaining('已离线 3/3'), findsOneWidget);
  });

  testWidgets('阅读器搜索与下载范围和取消操作互不影响，下载进度同步到结果页', (tester) async {
    final db = _CachedSearchBooks()..range = ['b', 'c']..pending = Completer<void>();
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(MaterialApp(home: OfflineBook(library: db, book: db.bookInfo)));
    await tester.pumpAndSettle();
    expect(find.textContaining('范围 2 – 3'), findsOneWidget);
    await _tap(tester, find.text('下载缺失'));
    expect(db.reads, [1]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: OfflineBook(
        library: db, book: db.bookInfo, query: '雪', onMatches: (_) {})));
    await tester.pumpAndSettle();
    expect(find.textContaining('范围 1 – 3'), findsOneWidget);
    expect(db.reads, [1, 0]);
    await _tap(tester, find.text('停止'));
    db.cachedRead.complete();
    await tester.pumpAndSettle();
    expect(find.text('停止下载'), findsOneWidget);
    expect(find.textContaining('找到'), findsNothing);
    await _tap(tester, find.byIcon(Icons.search));
    expect(find.text('找到 1 处'), findsOneWidget);
    db.pending!.complete();
    await tester.pumpAndSettle();
    expect(db.reads, [1, 0, 0, 2]);
    expect(find.textContaining('已离线 3/3'), findsOneWidget);
    expect(find.text('停止下载'), findsNothing);
    expect(find.text('找到 1 处'), findsOneWidget);
  });

  testWidgets('阅读器取消下载保留当前搜索，失败的下载不会清除搜索结果', (tester) async {
    final db = _CachedSearchBooks()..pending = Completer<void>();
    db.bookInfo['origin'] = 'remote';
    await tester.pumpWidget(MaterialApp(home: OfflineBook(
        library: db, book: db.bookInfo, onMatches: (_) {})));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('下载缺失'));
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('停止下载'));
    expect(find.text('停止'), findsOneWidget);
    db.cachedRead.complete();
    db.pending!.complete();
    await tester.pumpAndSettle();
    expect(db.reads, [1, 0]);
    expect(find.text('找到 1 处'), findsOneWidget);
    db.failRead = true;
    await _tap(tester, find.text('下载缺失'));
    await _tap(tester, find.byIcon(Icons.search));
    expect(find.text('找到 1 处'), findsOneWidget);
    expect(find.text('下载失败 2 章'), findsOneWidget);
    expect(find.textContaining('这个书源无法读取正文'), findsOneWidget);
  });

  for (final cancel in [false, true]) {
    testWidgets('offline download survives navigation and reattaches, cancel=$cancel', (tester) async {
      final db = _OnlineBooks()..pending = Completer<void>();
      db.bookInfo['origin'] = 'remote';
      Widget screen() => MaterialApp(home: OfflineBook(library: db, book: db.bookInfo));
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      await _tap(tester, find.text('下载缺失'));
      expect(db.reads, [1]);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.text('停止'), findsOneWidget);
      if (cancel) await _tap(tester, find.text('停止'));
      db.pending!.complete();
      await tester.pumpAndSettle();
      expect(db.reads, cancel ? [1] : [1, 2]);
      expect(find.text('停止'), findsNothing);
      expect(find.textContaining(cancel ? '已离线 1/3' : '已离线 3/3'), findsOneWidget);
    });
  }

  testWidgets('cancelled search ignores late data and changing the range discards stale hits', (tester) async {
    final pending = Completer<void>();
    final db = _Books()..pending = pending;
    await tester.pumpWidget(
      MaterialApp(
        home: OfflineBook(library: db, book: db.bookInfo),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '雪');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await _tap(tester, find.text('停止'));
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('找到'), findsNothing);
    final slider = find.byType(RangeSlider);
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(1, 2));
    await tester.pump();
    await _tap(tester, find.byIcon(Icons.search));
    expect(find.text('找到 2 处'), findsOneWidget);
    expect(find.text('第一章'), findsNothing);
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(0, 1));
    await tester.pump();
    expect(find.textContaining('找到'), findsNothing);
    expect(find.text('第一章'), findsOneWidget);
  });

  testWidgets('selection creates a bookmark and the contents sheet jumps to the selected character', (
    tester,
  ) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    _pages(tester).onSelection(ReaderSelection.bookmark, 2, '雪');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '冬日');
    await _tap(tester, find.text('确认'));
    expect(db.bookmarks.single['chapterPos'], 2);
    expect(db.bookmarks.single['bookText'], '雪');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _menu(tester, '下一章');
    expect(db.saved.last, (1, 0));
    await _menu(tester, '目录');
    await _tap(tester, find.text('书签'));
    await _tap(tester, find.text('冬日'));
    expect(db.saved.last, (0, 2));
    await _menu(tester, '目录');
    await _tap(tester, find.text('第三章'));
    expect(db.saved.last, (2, 0));
    _pages(tester).onSelection(ReaderSelection.dictionary, 0, '明月');
    await tester.pumpAndSettle();
    expect(find.text('请在规则管理中启用词典'), findsOneWidget);
  });

  testWidgets('reader retries the failed chapter and applies size and animation changes', (tester) async {
    final db = _Books()..failRead = true;
    db.bookInfo['readConfig'] = '{"pageAnim":0}';
    final styles = <Map>[];
    final sizes = <double>[];
    await tester.pumpWidget(_reader(db, style: styles.add, size: sizes.add));
    await tester.pumpAndSettle();
    expect(find.textContaining('章节暂不可用'), findsOneWidget);
    expect(db.saved, isEmpty);
    db.failRead = false;
    await _tap(tester, find.text('重试'));
    expect(_pages(tester).text, db.bodies.first);
    expect(_pages(tester).mode, 5);
    await _menu(tester, '界面');
    expect(find.text('应用'), findsNothing);
    expect(find.text('共用布局'), findsOneWidget);
    expect(find.text('仿真'), findsOneWidget);
    expect(find.text('淡入'), findsNothing);
    expect(find.descendant(of: find.byType(ReadingPanel), matching: find.byType(Slider)), findsNWidgets(4));
    final sizeRow = find.ancestor(of: find.text('字号'), matching: find.byType(Row)).first;
    await tester.ensureVisible(sizeRow);
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.descendant(of: sizeRow, matching: find.byType(Slider))).onChanged!(16);
    await tester.pumpAndSettle();
    expect(_pages(tester).style.fontSize, 21);
    expect(sizes, isEmpty);
    await tester.ensureVisible(find.text('滑动'));
    await _tap(tester, find.text('滑动'));
    await tester.tapAt(const Offset(20, 12));
    await tester.pumpAndSettle();
    expect(sizes.single, 21);
    expect(styles.single['animation'], 2);
    expect(db.bookInfo['readConfig'], isNull);
    expect(_pages(tester).mode, 2);
    expect(_pages(tester).style.fontSize, 21);
  });

  List<Map> papers() => [
    for (var i = 0; i < 6; i++) ...[
      {...defaultPapers.first, 'name': '配色$i', 'layout': {'size': 20 + i, 'animation': 5, 'inkAnimation': 2}},
      {...defaultPapers.last, 'name': '配色$i夜', if (i == 3) 'image': 'custom'},
    ],
  ];

  testWidgets('墨水屏分别记住主题和共用布局，关闭共用后恢复原字号和动画', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add, ink: true, layout: {
      'styles': papers(), 'day': 0, 'night': 1, 'animation': 3, 'inkAnimation': 5, 'font': 2,
    }));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await _tap(tester, find.byType(Checkbox));
    expect(_pages(tester).style.fontSize, 25);
    expect(_pages(tester).mode, 2);
    await _tap(tester, find.text('配色1'));
    expect(_pages(tester).style.fontSize, 25);
    await _tap(tester, find.byType(Checkbox));
    expect(_pages(tester).style.fontSize, 21);
    expect(_pages(tester).style.fontFamily, 'monospace');
    await _tap(tester, find.text('配色0'));
    expect(_pages(tester).style.fontSize, 20);
    expect(_pages(tester).mode, 3);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final style = styles.single;
    expect(style['sharedLayout']['animation'], 5);
    expect(style['sharedLayout']['inkAnimation'], 2);
    expect(style['styles'][0]['layout']['animation'], 5);
    expect(style['styles'][0]['layout']['inkAnimation'], 3);
  });

  testWidgets('删除首个阅读主题后保留日夜配色和后续背景图片编号', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add, layout: {'styles': papers(), 'day': 0, 'night': 1}));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await tester.longPress(find.text('配色0'));
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('删除'));
    final style = styles.single;
    expect(paperPairs(style['styles']), hasLength(5));
    expect(readingPaper(style, false)['name'], '配色1');
    expect(readingPaper(style, true)['name'], '配色1夜');
    expect(style['styles'][5]['slot'], 7);
    expect(_pages(tester).style.fontSize, 21);
  });

  testWidgets('新增主题和删除只操作当前日夜配对', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add, layout: {'styles': papers(), 'day': 0, 'night': 1}));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await _tap(tester, find.bySemanticsLabel('新建主题'));
    expect(find.text('文字'), findsOneWidget);
    await _tap(tester, find.byTooltip('删除'));
    expect(paperPairs(styles.single['styles']), hasLength(6));
    expect(readingPaper(styles.single, false)['name'], '配色5');
    expect(readingPaper(styles.single, true)['name'], '配色5夜');
  });

  testWidgets('在信息弹窗调整位置时，时间只在一个位置显示', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await _tap(tester, find.bySemanticsLabel('信息'));
    await _tap(tester, find.text('中').first);
    await _tap(tester, find.text('时间').last);
    expect(find.text('时间'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(styles.single['tipHeaderLeft'], 0);
    expect(styles.single['tipHeaderMiddle'], 2);
  });

  testWidgets('主题图片和排版保留三种入口，取消或输入错误时留在主题并显示提示', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await tester.longPress(find.text('纸张'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('选择图片'));
    double y(String name) => tester.getCenter(find.text(name)).dy;
    expect(y('系统图片选择器'), lessThan(y('系统文件选择器')));
    expect(y('系统文件选择器'), lessThan(y('自带文件选择器')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('导出'));
    expect(y('系统文件夹选择器'), lessThan(y('自带文件夹选择器')));
    expect(y('自带文件夹选择器'), lessThan(y('手动输入')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('背景透明度'), findsOneWidget);
    for (final cancel in [true, false]) {
      await _tap(tester, find.byTooltip('导入'));
      expect(y('系统文件选择器'), lessThan(y('自带文件选择器')));
      expect(y('自带文件选择器'), lessThan(y('网络导入')));
      await _tap(tester, find.text('网络导入'));
      expect(find.text('输入地址'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.enterText(find.byType(TextFormField), 'invalid');
      await _tap(tester, find.text(cancel ? '取消' : '确定'));
      expect(find.text('导入失败，请检查排版包及文件来源'), cancel ? findsNothing : findsOneWidget);
      expect(find.text('背景透明度'), findsOneWidget);
    }
    await _tap(tester, find.byTooltip('删除'));
    expect(find.text('数量已是最少,不能删除.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('数量已是最少,不能删除.'), findsNothing);
    expect(styles, isEmpty);
  });

  testWidgets('长按编辑背景，预设保留日夜配对，返回立即保存样式', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add));
    await tester.pumpAndSettle();
    await _menu(tester, '界面');
    await tester.longPress(find.text('纸张'));
    await tester.pumpAndSettle();
    expect(find.text('背景透明度'), findsOneWidget);
    expect(find.byTooltip('导入'), findsOneWidget);
    expect(find.byTooltip('导出'), findsOneWidget);
    await _tap(tester, find.text('恢复'));
    await _tap(tester, find.text('纯白极简'));
    await _tap(tester, find.text('文字下划线'));
    await _tap(tester, find.text('深色状态栏图标'));
    await _tap(tester, find.byTooltip('编辑'));
    await tester.enterText(find.byType(TextFormField), '清晨');
    await _tap(tester, find.text('确定'));
    expect(find.text('清晨'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // The preset enables indentation, which is rendered on a worker isolate.
    for (var i = 0; i < 100 && styles.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(styles, hasLength(1));
    final style = styles.single;
    expect(style['underline'], isTrue);
    expect(readingPaper(style, false)['name'], '清晨');
    expect(readingPaper(style, false)['darkStatusIcon'], isFalse);
    expect(readingPaper(style, true)['name'], '清晨夜');
    expect(readingPaper(style, true)['background'], 0xff000000);
  });

  testWidgets('滑动阈值和按键需要确认，重新打开保留按键，实体键可翻页', (tester) async {
    final db = _Books();
    final styles = <Map>[];
    await tester.pumpWidget(_reader(db, style: styles.add));
    await tester.pumpAndSettle();
    await _menu(tester, '阅读设置');
    expect(tester.getSize(find.byType(ReadingPanel)).height, 360);
    expect(find.text('应用'), findsNothing);
    await _tap(tester, find.text('屏幕超时'));
    await _tap(tester, find.text('5分钟'));
    Future<void> open(String name) async {
      final row = find.text(name);
      await tester.scrollUntilVisible(row, 150,
          scrollable: find.descendant(of: find.byType(ReadingPanel), matching: find.byType(Scrollable)).first);
      await Scrollable.ensureVisible(tester.element(row), alignment: .5);
      await tester.pumpAndSettle();
      await _tap(tester, row);
    }
    await open('滑动翻页阈值');
    expect(find.text('滑动翻页阈值（0 = 系统默认值）'), findsOneWidget);
    await _tap(tester, find.text('1'));
    await _tap(tester, find.text('确认'));
    await open('自定义翻页按键');
    await _tap(tester, find.widgetWithText(TextField, '下一页按键'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('确认'));
    await open('自定义翻页按键');
    expect(find.text('30'), findsOneWidget);
    await _tap(tester, find.text('重置'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(styles.single['pageTouchSlop'], 1);
    expect(styles.single['keepLight'], '300');
    expect(styles.single['nextKeyCodes'], '30');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    expect(db.saved.last, (1, 0));
  });

  testWidgets('正文菜单展开后再显示帮助，动画期间点击正文不穿透、不提前收起', (tester) async {
    final db = _Books();
    var help = 0;
    await tester.pumpWidget(_reader(db, onMenuHelp: () => help++));
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(ReadingPages));
    final bar = find.byType(AppBar);
    final bottom = find.byTooltip('阅读设置');
    await tester.tapAt(center);
    await tester.pump();
    expect(tester.getBottomLeft(bar).dy, 0);
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(bar).dy, inExclusiveRange(-78, 0));
    final midway = tester.getCenter(bottom).dy;
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 109));
    expect(help, 0);
    await tester.pump(const Duration(milliseconds: 2));
    expect(tester.getTopLeft(bar).dy, 0);
    expect(tester.getCenter(bottom).dy, lessThan(midway));
    expect(help, 1);
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(bar).dy, inExclusiveRange(-78, 0));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 91));
    expect(bar, findsNothing);
    expect(help, 1);
    expect(db.saved.last, (0, 0));
  });

  testWidgets('系统关闭动效后正文菜单和首次帮助在第一帧显示', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    var help = 0;
    await tester.pumpWidget(_reader(_Books(), onMenuHelp: () => help++));
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(ReadingPages));
    await tester.tapAt(center);
    await tester.pump();
    expect(help, 1);
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
    await tester.tapAt(center);
    await tester.pump();
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('电子纸的正文菜单和首次帮助立即显示，短屏可以滚动到底栏', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 200);
    addTearDown(tester.view.reset);
    var help = 0;
    await tester.pumpWidget(_reader(_Books(), ink: true, onMenuHelp: () => help++));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ReadingPages));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
    expect(help, 1);
    expect(find.byTooltip('关闭自动亮度'), findsNothing);
    final button = find.byTooltip('阅读设置');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    expect(help, 1);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 320));
    await tester.pump();
    expect(find.byType(AppBar), findsNothing);
  });

  test('隐藏亮度调节控件时跟随系统，重新显示仍使用独立的日夜亮度', () {
    final style = <String, dynamic>{'brightnessAuto': false, 'brightness': 84, 'nightBrightness': 0};
    expect(readerScreenBrightness({}, false), isNull);
    expect(readerScreenBrightness(style, false), 84 / 255);
    expect(readerScreenBrightness(style, true), 1 / 255);
    style['showBrightnessView'] = false;
    expect(readerScreenBrightness(style, false), isNull);
    expect(readerScreenBrightness(style, true), isNull);
    style['showBrightnessView'] = true;
    expect(readerScreenBrightness(style, false), 84 / 255);
    expect(readerScreenBrightness(style, true), 1 / 255);
    expect(style['nightBrightness'], 0);
  });

  testWidgets('正文短暂失焦不反复切换沉浸模式，菜单开关和离页更新系统栏', (tester) async {
    final modes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') modes.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(_reader(_Books(), layout: const {
      'hideStatusBar': true, 'hideNavigationBar': true, 'showBrightnessView': false, 'brightnessAuto': false,
    }));
    await tester.pumpAndSettle();
    final full = SystemUiMode.immersiveSticky.toString(), bars = SystemUiMode.edgeToEdge.toString();
    expect(modes.last, full);
    modes.clear();
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pumpAndSettle();
    }
    expect(modes, isEmpty);
    final center = tester.getCenter(find.byType(ReadingPages));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(find.byTooltip('开启自动亮度'), findsNothing);
    expect(modes, [bars]);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(modes, [bars, full]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(modes, [bars, full, bars]);
  });

  testWidgets('阅读菜单切换亮度位置和自动亮度后保存', (tester) async {
    final styles = <Map>[];
    await tester.pumpWidget(_reader(_Books(), style: styles.add));
    await tester.pumpAndSettle();
    await _menu(tester, '亮度条移到右侧');
    expect(styles.single['brightnessVwPos'], true);
    await _tap(tester, find.byTooltip('关闭自动亮度'));
    expect(styles.last['brightnessAuto'], false);
    expect(find.byTooltip('亮度条移到左侧'), findsOneWidget);
  });

  testWidgets('连续跳转只确认一次，返回可恢复到第一次跳转前的位置', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db, chapters: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    Future<void> seek(double value) async {
      final slider = tester.widget<Slider>(find.byKey(const ValueKey('readingProgress')));
      slider.onChanged!(value);
      await tester.pump();
      expect(find.text('章节跳转确认'), findsNothing);
      slider.onChangeEnd!(value);
      await tester.pumpAndSettle();
    }
    await seek(2);
    expect(find.text('确定要跳转章节吗？'), findsOneWidget);
    await _tap(tester, find.text('否'));
    expect(db.saved.last, (0, 0));
    await seek(2);
    await _tap(tester, find.text('是'));
    expect(db.saved.last, (2, 0));
    await _tap(tester, find.byType(ReadingPages));
    await seek(1);
    expect(db.saved.last, (1, 0));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('是否恢复到跳转前的阅读进度？'), findsOneWidget);
    await _tap(tester, find.text('是'));
    expect(db.saved.last, (0, 0));
    await _tap(tester, find.byType(ReadingPages));
    await seek(2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(db.saved.last, (0, 0));
  });

  testWidgets('隐藏附加区域后保留书名，工具栏跟随纸张，禁用返回只在菜单关闭时生效', (tester) async {
    final db = _Books();
    final reader = LibraryReader(
      library: db, url: 'sample.txt', recordTime: false, fontSize: 20,
      style: const {'disableReturnKey': true, 'showReadTitleAddition': false, 'readBarStyleFollowPage': true},
      dark: false, onStyle: (_) {}, onFontSize: (_) {},
    );
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Material(
      child: TextButton(onPressed: () => Navigator.push<void>(context,
        MaterialPageRoute(builder: (_) => reader)), child: const Text('从书架打开')),
    ))));
    await _tap(tester, find.text('从书架打开'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.bottom, isNull);
    expect(bar.backgroundColor, Color(defaultPapers.first['background'] as int));
    expect(bar.foregroundColor, Color(defaultPapers.first['color'] as int));
    expect(find.text('山海'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('从书架打开'), findsOneWidget);
  });

  testWidgets('首次点击区域设置关闭后无需触屏即可用 PageDown 和 PageUp 翻页', (tester) async {
    final db = _Books();
    var seen = false;
    await tester.pumpWidget(_reader(db, onGridHelp: () => seen = true));
    await tester.pumpAndSettle();
    expect(find.text('点击区域设置'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(db.saved.last, (0, 0));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(seen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(db.saved.last, (1, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(db.saved.last, (0, 0));
  });

  testWidgets('物理空格翻页，返回先停止自动翻页', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(db.saved.last, (1, 0));
    await _menu(tester, '自动翻页');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 3));
    expect(db.saved.last, (1, 0));
    await _tap(tester, find.byType(ReadingPages));
    expect(find.byTooltip('自动翻页'), findsOneWidget);
  });

  testWidgets('朗读设置即时保存开关，调节定时后点闹钟才保存默认值', (tester) async {
    final styles = <Map>[];
    final audio = <(String, bool)>[];
    await tester.pumpWidget(_reader(_SpeechBooks(), style: styles.add, saveAudio: (key, value) async {
      audio.add((key, value));
    }));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ReadingPages));
    await tester.longPress(find.byTooltip('朗读'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('设置'));
    expect(find.text('朗读设置'), findsOneWidget);
    final settings = find.byType(AloudPreferences);
    expect(tester.getSize(settings).width, tester.getSize(find.byType(LibraryReader)).width * .9);
    final phone = find.descendant(of: settings, matching: find.byType(Switch)).at(1);
    expect(tester.widget<Switch>(phone).onChanged, isNull);
    await _tap(tester, find.text('忽略音频焦点'));
    expect(tester.widget<Switch>(phone).onChanged, isNotNull);
    await _tap(tester, find.text('来电期间暂停朗读'));
    await _tap(tester, find.text('朗读服务唤醒锁'));
    expect(audio, [('ignoreAudioFocus', true), ('pauseReadAloudWhilePhoneCalls', true), ('readAloudWakeLock', true)]);
    await _tap(tester, find.text('媒体按钮•上一首|下一首'));
    expect(styles.single['mediaButtonPerNext'], true);
    await _tap(tester, find.text('按页分段朗读'));
    expect(styles.last['readAloudByPage'], true);
    await _tap(tester, find.text('流式播放音频'));
    expect(styles.last['streamReadAloudAudio'], true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final timer = find.descendant(of: find.byType(NarrationPanel), matching: find.byType(Slider)).first;
    await tester.ensureVisible(timer);
    await tester.pumpAndSettle();
    await _tap(tester, timer);
    expect(styles, hasLength(3));
    await _tap(tester, find.byTooltip('定时'));
    expect(styles.last['readAloudByPage'], true);
    expect(styles.last['mediaButtonPerNext'], true);
    expect(styles.last['streamReadAloudAudio'], true);
    expect(styles.last['ttsTimer'], 90);
  });

  testWidgets('slow swipe turns a page but a short drag cancels with text selection disabled', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db, select: false));
    await tester.pumpAndSettle();
    expect(_pages(tester).selectText, isFalse);
    expect(find.byType(SelectionArea), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
    Future<void> swipe(double distance) async {
      final gesture = await tester.startGesture(tester.getCenter(find.byType(ReadingPages)));
      await gesture.moveBy(const Offset(-24, 0));
      await gesture.moveBy(Offset(-distance, 0));
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();
    }
    await swipe(20);
    expect(db.saved.last, (0, 0));
    await swipe(260);
    expect(db.saved.last, (1, 0));
  });

  testWidgets('automatic paging pauses in the background and stops at the last chapter', (tester) async {
    final db = _Books();
    await tester.pumpWidget(_reader(db));
    await tester.pumpAndSettle();
    await _menu(tester, '自动翻页');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 4));
    expect(db.saved.last, (0, 0));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (final expected in [1, 2, 2]) {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(db.saved.last, (expected, 0));
    }
    await _tap(tester, find.byType(ReadingPages));
    expect(find.byTooltip('自动翻页'), findsOneWidget);
  });

  test('manga switches respect Android defaults and never restore live motion', () {
    expect(readerTarget(32 | 64, true), 1);
    expect(readerTarget(64 | 256, true), 0);
    expect(readerTarget(64, false), 0);
    expect(readerTarget(64, true), 2);
    expect(mangaOptions({}), defaultMangaFlags);
    expect(mangaOptions({'hideMangaTitle': true}), 128 | 512);
    for (final flags in [0, 128, 4 | 32 | 64, 512 | 256, 1020]) {
      final values = androidPreferences(androidConfig({'mangaFlags': flags | 1}));
      expect(values['mangaFlags'], flags);
      expect(portableSettings({'mangaFlags': flags | 2})['mangaFlags'], flags);
    }
    expect(portableSettings({'mangaFlags': -1, 'mangaSpeed': 0, 'mangaPreDownloadNum': 10000}), isEmpty);
    expect(mangaPreload(10, 21, [[30, 2], [10, 2], [20, 2]], 2), [31, 30]);
  });

  testWidgets('窄屏漫画菜单键打开单行翻章栏，空分卷不允许拖页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.reset);
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', chapter: 1, flags: 128,
      settings: const {}, save: (_, _) {}, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(MangaPages)), const Size(320, 640));
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    final slider = find.byType(Slider);
    final bar = find.byType(AppBar);
    expect(tester.getBottomLeft(bar).dy, 0);
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(bar).dy, inExclusiveRange(-80, 0));
    expect(tester.getCenter(slider).dy, greaterThan(586));
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(bar).dy, 0);
    expect(tester.widget<Slider>(slider).onChanged, isNull);
    final center = tester.getCenter(slider);
    expect(center.dx, closeTo(160, 1));
    expect(center.dy, closeTo(586, 2));
    for (final title in ['上一章', '下一章']) {
      expect(tester.getCenter(find.text(title)).dy, closeTo(center.dy, 1));
    }
    final next = tester.widget<MangaPages>(find.byType(MangaPages)).rows[2]['id'];
    await _tap(tester, find.text('下一章'));
    expect(db.saved.last, (2, 0));
    expect(find.text('第三章'), findsOneWidget);
    expect(tester.widget<MangaPages>(find.byType(MangaPages)).state['current'], next);
    expect(find.byType(Slider), findsOneWidget);
    await _tap(tester, find.text('上一章'));
    expect(db.saved.last, (1, 0));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(bar).dy, inExclusiveRange(-80, 0));
    expect(tester.getCenter(slider).dy, greaterThan(center.dy));
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getBottomLeft(bar).dy, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(slider, findsNothing);
  });

  testWidgets('电子纸主题的漫画菜单立即打开和关闭', (tester) async {
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', chapter: 1, flags: 128,
      settings: const {'themeMode': '3'}, save: (_, _) {}, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('漫画页脚配置居中显示，窄屏放大字体后仍能修改下方选项', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    addTearDown(tester.view.reset);
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    final saves = <String, Object>{};
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', flags: defaultMangaFlags,
      settings: const {}, save: (k, v) => saves[k] = v, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(MangaPages));
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, find.text('页脚配置'));
    final panel = find.byType(MangaFooterPanel);
    expect(tester.getRect(panel), const Rect.fromLTWH(16, 240.5, 380, 411));
    tester.view.physicalSize = const Size(320, 480);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('居中'));
    await _tap(tester, find.text('居中'));
    expect(mangaFlags(saves['mangaFooter'] as String)['center'], isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('漫画滤镜和墨水屏可逐级调整，拖动结束再应用，退出后保留设置', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    addTearDown(tester.view.reset);
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    final saves = <String, Object>{'mangaThreshold': 254};
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', flags: defaultMangaFlags | 4,
      settings: saves, save: (k, v) => saves[k] = v, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    final pages = find.byType(MangaPages);
    Future<void> open(String label) async {
      if (find.byTooltip('更多选项').evaluate().isEmpty) await _tap(tester, pages);
      await _tap(tester, find.byTooltip('更多选项'));
      await tester.ensureVisible(find.text(label));
      await _tap(tester, find.text(label));
    }
    Future<void> close() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await open('墨水屏设置');
    expect(tester.getCenter(find.text('254')).dy, closeTo(463.5, 1));
    await _tap(tester, find.byTooltip('加'));
    await _tap(tester, find.byTooltip('加'));
    expect(find.text('255'), findsOneWidget);
    await close();
    expect(saves['mangaThreshold'], 255);
    await open('墨水屏设置');
    await close();
    expect(saves['mangaThreshold'], 255);
    await open('滤镜');
    expect(find.byType(Slider), findsNWidgets(5));
    final red = find.byType(Slider).at(1);
    tester.widget<Slider>(red).onChanged!(43);
    await tester.pump();
    expect(find.text('43'), findsOneWidget);
    expect(tester.widget<MangaPages>(pages).state['color'], '');
    tester.widget<Slider>(red).onChangeEnd!(43);
    await tester.pump();
    await _tap(tester, find.byTooltip('减').at(1));
    await close();
    expect(mangaColors(saves['mangaColor'] as String), [0, 42, 0, 0, 0]);
    await open('滤镜');
    expect(find.text('42'), findsOneWidget);
    await _tap(tester, find.text('重置'));
    await close();
    expect(saves['mangaColor'], '');
  });

  testWidgets('manga settings limit automatic motion to one session and keep the current volume', (tester) async {
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    final flags = <int>[];
    final saves = <String, Object>{};
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', chapter: 1, flags: 128 | 2,
      settings: const {}, save: (k, v) => saves[k] = v, onFlags: flags.add,
    )));
    await tester.pumpAndSettle();
    MangaPages pages() => tester.widget<MangaPages>(find.byType(MangaPages));
    Finder toggle(String label) => find.ancestor(
      of: find.text(label), matching: find.byType(PopupMenuItem<int>),
    );
    expect(pages().state['flags'], 128);
    expect(pages().state['threshold'], 150);
    expect(pages().state['speed'], 3);
    await _tap(tester, find.byType(MangaPages));
    await _tap(tester, find.byTooltip('更多选项'));
    expect(find.text('预下载10页'), findsOneWidget);
    expect(find.text('翻页速度 3'), findsNothing);
    expect(find.text('禁用水平翻页效果'), findsNothing);
    await _tap(tester, toggle('开启自动翻页'));
    expect(flags, isEmpty);
    expect(pages().state['mode'], 0);
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, find.text('翻页速度 3'));
    final picker = tester.widget<ReaderNumberPicker>(find.byType(ReaderNumberPicker));
    expect(picker.config['min'], 1);
    expect(picker.config['max'], 9999);
    picker.onResult(121);
    await tester.pumpAndSettle();
    expect(saves['mangaSpeed'], 121);
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, toggle('开启滚动'));
    expect(pages().state['flags'], 128 | 2);
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, toggle('水平滚动'));
    expect(flags, [128 | 16]);
    expect(pages().state['snap'], isFalse);
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, find.text('预下载10页'));
    final download = tester.widget<ReaderNumberPicker>(find.byType(ReaderNumberPicker));
    expect(download.config['min'], 0);
    expect(download.config['max'], 9999);
    download.onResult(0);
    await tester.pumpAndSettle();
    expect(saves['mangaPreDownloadNum'], 0);
    await _tap(tester, find.byTooltip('更多选项'));
    await _tap(tester, toggle('开启滚动'));
    await _tap(tester, find.byTooltip('更多选项'));
    expect(find.text('禁用水平翻页效果'), findsOneWidget);
    await _tap(tester, toggle('禁用翻页动画'));
    await _tap(tester, find.byTooltip('更多选项'));
    expect(find.text('禁用水平翻页效果'), findsNothing);
    await _tap(tester, toggle('开启自动翻页'));
    await tester.tapAt(tester.getCenter(find.byType(MangaPages)));
    await tester.pumpAndSettle();
    expect(pages().state['mode'], 1);
    expect(pages().state['millis'], 121000);
    expect(db.saved.last, (1, 0));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('漫画系统窗口短暂抢焦点时暂停计时但不反复开关全屏，菜单和离页恢复系统栏', (tester) async {
    final modes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') modes.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', chapter: 1, flags: 128,
      settings: const {}, save: (_, _) {}, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    final full = SystemUiMode.immersiveSticky.toString(), bars = SystemUiMode.edgeToEdge.toString();
    expect(modes.last, full);
    modes.clear();
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pumpAndSettle();
      expect(tester.widget<MangaPages>(find.byType(MangaPages)).state['visible'], state == AppLifecycleState.resumed);
      expect(modes, isEmpty);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(modes, [bars]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(modes, [bars, full]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(modes, [bars, full, bars]);
  });

  testWidgets('漫画按页结算前台阅读时长，暂停与恢复之间不计时，关闭统计仍存进度', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    for (final record in [true, false]) {
      final db = _Books();
      for (final row in db.entries) {
        row['isVolume'] = 1;
      }
      await tester.pumpWidget(MaterialApp(home: LibraryManga(
        library: db, url: 'comic', flags: defaultMangaFlags,
        settings: {if (!record) 'record': false}, save: (_, _) {}, onFlags: (_) {},
      )));
      await tester.pumpAndSettle();
      expect(db.times, isEmpty);
      // The database stores wall clock timestamps, independent of the animation clock.
      Future<void> read() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      await read();
      await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
      await tester.pumpAndSettle();
      expect(db.saved.last, (1, 0));
      expect(db.times, hasLength(record ? 1 : 0));
      await read();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(db.times, hasLength(record ? 2 : 0));
      await read();
      final resumed = DateTime.now().millisecondsSinceEpoch;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await read();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(db.times, hasLength(record ? 3 : 0));
      if (record) {
        expect(db.times.first.$3, db.times[1].$2);
        expect(db.times[1].$3, lessThan(resumed));
        expect(db.times.last.$2, greaterThanOrEqualTo(resumed));
        for (final (name, start, end) in db.times) {
          expect(name, '山海');
          expect(end, greaterThan(start));
        }
      }
    }
  });

  testWidgets('manga never queues a volume outside the simulated daily limit', (tester) async {
    final db = _Books()..visible = 1;
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    await tester.pumpWidget(MaterialApp(home: LibraryManga(
      library: db, url: 'comic', flags: defaultMangaFlags,
      settings: const {}, save: (_, _) {}, onFlags: (_) {},
    )));
    await tester.pumpAndSettle();
    final view = tester.widget<MangaPages>(find.byType(MangaPages));
    expect(view.rows.length, 1);
    expect(view.state['tail'], 'end');
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pumpAndSettle();
    expect(db.saved.last, (0, 0));
  });

  testWidgets('a manga volume heading is readable without image downloads or the original source', (tester) async {
    final db = _Books();
    for (final row in db.entries) {
      row['isVolume'] = 1;
    }
    db.saved.add((0, 17));
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryManga(
          library: db,
          url: 'comic',
          chapter: 1,
          flags: 0,
          settings: const {},
          save: (_, _) {},
          onFlags: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第二章'), findsOneWidget);
    expect(find.textContaining('1/0'), findsNothing);
    expect(db.saved.last, (1, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pumpAndSettle();
    expect(db.saved.last, (2, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pumpAndSettle();
    expect(db.saved.last, (1, 0));
  });

  testWidgets('a manga with a removed source reports unavailable chapters and still offers the directory', (
    tester,
  ) async {
    final db = _Books();
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryManga(
          library: db,
          url: 'comic',
          onBookSource: (book) async {
            if (++changes == 1) return null;
            db.entries.first.addAll({'title': '新卷', 'isVolume': 1});
            return 'new';
          },
          flags: 0,
          settings: const {},
          save: (_, _) {},
          onFlags: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('漫画来源已删除'), findsOneWidget);
    await _tap(tester, find.text('重试'));
    await _tap(tester, find.text('目录'));
    await _tap(tester, find.text('第二章'));
    expect(find.textContaining('漫画来源已删除'), findsOneWidget);
    expect(db.saved, isEmpty);
    await _tap(tester, find.text('换源'));
    expect(find.textContaining('漫画来源已删除'), findsOneWidget);
    await _tap(tester, find.text('换源'));
    expect(find.text('新卷'), findsOneWidget);
    expect(db.saved.last, (0, 0));
  });
}
