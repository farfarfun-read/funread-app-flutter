import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Int32List;
import 'dart:ffi' show Abi;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart' hide Intent;
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewController, WebViewCookieManager;
import 'package:path_provider/path_provider.dart';

import 'package:receive_intent/receive_intent.dart';
import 'package:uri_content/uri_content.dart';

import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'about.dart';
import 'android_components.dart';
import 'document.dart';
import 'document_tree.dart' show documentDisplayName;
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'api.dart';
import 'bookmarks.dart';
import 'book_management.dart';
import 'share_json.dart';
import 'chapter_bar.dart' show ReaderDetails;
import 'change_cover.dart';
import 'check_source.dart';
import 'change_source.dart';
import 'library_book_info.dart';
import 'import_rows.dart';
import 'group_edit.dart';
import 'file_manager.dart';
import 'export_files.dart' show retainBookExportFolder, savedBookFolder, saveSharedBook;
import 'private_files.dart';
import 'open_android_file.dart';
import 'library_contents.dart';
import 'records.dart';
import 'edit_book.dart';
import 'library_backup.dart';
import 'local_backups.dart';
import 'local_book_import.dart';
import 'library_audio.dart';
import 'library_manga.dart';
import 'manga_cache.dart';
import 'manga_settings.dart';
import 'library_offline.dart';
import 'library_reader.dart';
import 'library_rules.dart';
import 'library_sources.dart';
import 'explore.dart' show ExploreListState;
import 'library_web.dart';
import 'link_rule.dart';
import 'main_navigation.dart';
import 'number_picker.dart';
import 'photo.dart';
import 'qr_actions.dart';
import 'cover_text.dart';
import 'reader_choice.dart';
import 'reader_theme.dart';
import 'reader_color.dart';
import 'reading_settings.dart' show defaultPapers, readerAnimations, saveReaderFont, saveArtwork, savePaper;
import 'rule_subscriptions.dart';
import 'shelf.dart';
import 'shelf_settings.dart';
import 'search_scope.dart';
import 'source_reader.dart';
import 'source_share.dart' show sensitiveSourceText;
import 'wait.dart' show waitMessage;
import 'web_file.dart';
import 'welcome.dart';

part 'library_shelf.dart';
part 'library_theme.dart';
part 'library_intents.dart';

const _assets = 'android/app/src/main/assets';
const _cover = 'assets/image_cover_default.jpg';
const _project = 'https://github.com/farfarfun-read/funread-app-flutter';
const _installed = String.fromEnvironment('FUNREAD_VERSION', defaultValue: 'v0.0.3');
const _dictRules = '$_assets/defaultData/dictRules.json';

const _speechDefaultsVersion = 6;

/// Older Flutter installs had no version marker. Never replace an edited
/// engine, and keep a partially deleted built-in collection as the user left it.
List<List<Map?>> speechDefaultChanges(List<Map> installed, List<Map> defaults) {
  final builtins = installed.where((row) => row['id'] is int && row['id'] < 0);
  if (builtins.isEmpty) return [for (final row in defaults) [null, row]];
  final baidu = defaults.where((row) => row['id'] == -100).firstOrNull;
  final old = builtins.where((row) => row['id'] == -100).firstOrNull;
  if (old == null || baidu == null || old['name'] != baidu['name'] ||
      old['contentType'] != baidu['contentType'] ||
      old['url'] != (baidu['url'] as String).replaceFirst('https://', 'http://') ||
      ![null, 0, false].contains(old['enabledCookieJar']) || ![null, '', '0'].contains(old['concurrentRate']) ||
      ['jsLib', 'header', 'loginUrl', 'loginUi', 'loginCheckJs'].any((key) => (old[key] ?? '') != '')) {
    return const [];
  }
  return [[old, {...old, 'url': baidu['url']}..remove('lastUpdateTime')]];
}

Future<int?> installSpeechDefaults(Library db, Object? version) async {
  if (version is int && version >= _speechDefaultsVersion) return null;
  final defaults = (jsonDecode(await defaultRuleInput('httpTts')) as List).cast<Map>();
  final changes = speechDefaultChanges(await db.speechEngines(), defaults);
  if (changes.isNotEmpty) await db.reviewRules('httpTts', changes);
  return _speechDefaultsVersion;
}

int releaseApk(List assets, Abi platform) {
  final abi = switch (platform) {
    Abi.androidArm64 => 'arm64-v8a',
    Abi.androidArm => 'armeabi-v7a',
    Abi.androidX64 => 'x86_64',
    _ => null,
  };
  if (abi == null) return -1;
  final variants = releaseAssets(assets);
  for (final (index, asset) in assets.indexed) {
    if (asset['name'] == 'funread-$abi.apk' && variants[index] == 'OFFICIAL') return index;
  }
  return -1;
}

({String tag, String page, String? apk, String notes})? readerUpdate(Map release, String local, Abi platform) {
  final tag = release['tag_name'];
  if (tag is! String || !RegExp(r'^(v\.?\d+\.\d+\.\d+|hourly-\d+)$').hasMatch(tag)) {
    throw const FormatException('未检测到有效版本号');
  }
  final page = '$_project/releases/tag/$tag';
  if (release['html_url'] != page) throw const FormatException('发布地址无效');
  // Hourly sequence numbers and release versions do not establish an upgrade order across channels.
  final sameChannel = tag.startsWith('hourly-') == local.startsWith('hourly-');
  if (sameChannel && !newerRelease(tag.replaceFirst('v.', 'v'), local.replaceFirst('v.', 'v'))) return null;
  final assets = release['assets'] ?? const [];
  final notes = release['body'] ?? '';
  if (assets is! List || notes is! String) throw const FormatException('发布内容无效');
  final index = sameChannel ? releaseApk(assets, platform) : -1;
  String? apk;
  if (index >= 0) {
    apk = '$_project/releases/download/$tag/${assets[index]['name']}';
    if (assets[index]['browser_download_url'] != apk) throw const FormatException('下载地址无效');
  }
  return (tag: tag, page: page, apk: apk, notes: notes);
}

Future<Map> _latestRelease() async {
  const endpoint = 'https://api.github.com/repos/farfarfun-read/funread-app-flutter/releases/latest';
  try {
    final (uri, body) = await sourceDocument(endpoint);
    if (uri.toString() != endpoint) throw const FormatException('发布地址无效');
    final release = jsonDecode(body);
    if (release is! Map) throw const FormatException('发布内容无效');
    return release;
  } on Exception {
    // GitHub's web release link still resolves when the anonymous API quota is exhausted.
    final (uri, _) = await sourceDocument('$_project/releases/latest');
    if (uri.pathSegments.isEmpty) throw const FormatException('发布地址无效');
    return {'tag_name': uri.pathSegments.last, 'html_url': uri.toString()};
  }
}

class LibraryHome extends StatefulWidget {
  const LibraryHome({super.key, required this.onDisplay});
  final void Function(Locale?, Map<String, dynamic>, int) onDisplay;

  @override
  State<LibraryHome> createState() => _LibraryHomeState();
}

class _LibraryHomeState extends State<LibraryHome> with WidgetsBindingObserver {
  StreamSubscription<Intent?>? _intents;
  final _refreshing = <String>{};
  final _covers = <(String, String), Future<Uint8List>>{};
  bool _handling = false;
  Library? _library;
  LibraryWeb? _web;
  List<String> get _visiblePages => [
    'bookshelf',
    if (_options['showDiscovery'] != false) 'explore',
    if (_options['showRss'] != false) 'rss',
    'my',
  ];
  late final _pages = PageController(
    initialPage: _visiblePages.indexOf(_options['defaultHomePage'] ?? 'bookshelf').clamp(0, 3),
  );
  final _scroll = ScrollController();
  final _explore = GlobalKey<ExploreListState>();
  StreamSubscription<Set<String>>? _changes;
  late Directory _directory;
  late File _settings;
  final _settingsRevision = ValueNotifier(0);
  Map<String, dynamic> _options = {};
  Future<void> _saving = Future.value();
  bool _welcoming = true;
  File? _background;
  String get _period => switch (displayMode(_options)) {
    '2' => 'night',
    '0' when WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark => 'night',
    _ => 'day',
  };
  Map<String, dynamic> _labels = {};
  String _label(String key, String fallback) => _labels[key] ?? fallback;
  bool get _folders => _options['folders'] == true;
  bool get _root => _folders && _group == -100;
  int _request = 0;
  List<Map> _groups = [];
  List? _items;
  String? _error;
  bool _importing = false, _reading = false;
  ShelfImport? _shelfImport;
  Future<void>? _dailyBackup;
  bool _mediaOpening = false;
  late final _mediaButtons = ReaderMediaButtons(_readFromMedia);
  final _readerPlayback = ReaderPlayback();

  int get _group => _options['group'] ?? (_folders ? -100 : -1);
  int get _sort => _options['sort'] ?? 0;
  int get _layout => _options['layout'] ?? 0;
  Library get db => _library!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_mediaButtons.handleKey);
    if (Platform.isAndroid) _mediaButtons.watchNotifications(_showPlayback);
    _open();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (appLanguages[_options['language']] == null) unawaited(_language());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!kDebugMode && state == AppLifecycleState.paused && (_reading || ModalRoute.of(context)?.isCurrent == true)) {
      unawaited(_autoBackup());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shelfImport?.stop();
    HardwareKeyboard.instance.removeHandler(_mediaButtons.handleKey);
    _readerPlayback.dispose();
    _mediaButtons.dispose();
    _request++;
    _intents?.cancel();
    _changes?.cancel();
    if (_library != null) {
      unawaited(stopSourceChecks(db));
      stopDownloads(db);
    }
    unawaited(_web?.stop().catchError((Object error, StackTrace stack) =>
        diagnostics.record('关闭传书服务', error, stack)));
    _library?.close();
    _scroll.dispose();
    _pages.dispose();
    _settingsRevision.dispose();
    super.dispose();
  }

  bool _showingWeb = false;

  Future<void> _webPanel() async {
    if (!mounted || _showingWeb || _importing || _library == null || ModalRoute.isCurrentOf(context) != true) return;
    _showingWeb = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReaderTheme(
            config: _colors,
            child: WebPanel(
              db: db,
              directory: _directory,
              running: _web,
              wakeLock: _options['webServiceWakeLock'] == true,
              port: _options['webPort'] ?? 1122,
              savePort: (port) => _save('webPort', port),
              onKeep: (service) {
                if (mounted) setState(() => _web = service);
              },
            ),
          ),
        ),
      );
    } finally {
      _showingWeb = false;
    }
  }

  void _applyPreferences() {
    final library = _library;
    if (library != null) {
      final focus = (library.ignoreAudioFocus, library.pauseReadAloudWhilePhoneCalls);
      library.preferences(_options);
      library.onRuleHelpRead = _options['ruleHelpVersion'] == 1 ? null : () => _save('ruleHelpVersion', 1);
      _mediaButtons.configure(_options);
      library.exportLabels = _labels;
      if (focus != (library.ignoreAudioFocus, library.pauseReadAloudWhilePhoneCalls)) {
        unawaited(changePlaybackFocus(library).catchError(_report));
      }
    }
    sourceUserAgent = _options['userAgent'] ?? defaultUserAgent;
    PaintingBinding.instance.imageCache.maximumSizeBytes = (_options['bitmapCacheSize'] ?? 50) * 1024 * 1024;
  }

  Future<void> _save(String key, Object value, {bool report = true}) {
    if (key == 'loadCoverOnlyWifi') _covers.clear();
    final previous = _options[key];
    setState(() => _options[key] = value);
    _applyPreferences();
    _settingsRevision.value++;
    final text = jsonEncode(_options);
    final pending = _saving.then((_) async {
      final file = await File('${_settings.path}.tmp').writeAsString(text, flush: true);
      await file.rename(_settings.path);
    });
    _saving = pending.catchError((Object error) {
      if (report) {
        _report(error);
      } else if (identical(_options[key], value)) {
        if (previous == null) {
          _options.remove(key);
        } else {
          _options[key] = previous;
        }
      }
    });
    return report ? _saving : pending;
  }

  void _report(Object error) => _showReport(error, const Duration(seconds: 4));

  void _showReport(Object error, Duration duration) {
    if (error is! String) diagnostics.record('书库', error, StackTrace.current);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error'), duration: duration));
  }

  Future<void> _language() async {
    final selected = appLanguages[_options['language']];
    final locale = selected ?? basicLocaleListResolution(
      WidgetsBinding.instance.platformDispatcher.locales, appLanguages.values,
    );
    final labels = jsonDecode(await rootBundle.loadString('assets/strings/$locale.json'));
    if (!mounted || selected != appLanguages[_options['language']]) return;
    _labels = labels;
    _library?.exportLabels = _labels;
    widget.onDisplay(selected, _labels, _options['fontScale'] ?? 0);
  }

  Future<void> _open() async {
    try {
      final support = await getApplicationSupportDirectory();
      if (!mounted) return;
      diagnostics.attach(support);
      _settings = File('${support.path}/preferences.json');
      if (await _settings.exists()) {
        _options = jsonDecode(await _settings.readAsString());
      } else if (Platform.isAndroid) {
        final root = support.parent;
        final package = root.path.split('/').last;
        final legacy = File('${root.path}/shared_prefs/${package}_preferences.xml');
        try {
          final configs = <String, dynamic>{};
          for (final key in ['readConfig', 'shareReadConfig', 'themeConfig']) {
            final file = File('${support.path}/$key.json');
            if (!await file.exists() || await file.length() > 1024 * 1024) continue;
            try {
              configs[key] = jsonDecode(await file.readAsString());
            } on FormatException {
              _report('无法读取旧版 $key，已保留原文件');
            }
          }
          final artwork = <String, String>{};
          _options = androidPreferences(await legacy.exists() ? await legacy.readAsString() : '<map/>',
              configs: configs, local: true, artwork: artwork);
          _options.addAll(await legacyLocalPreferences(root));
          if (await legacyExportBookFolder(root) case final String folder) _options['exportBookPath'] = folder;
          if (artwork.isNotEmpty) {
            _options['customWelcome'] ??= false;
            _options.addAll(await migrateLegacyArtwork(support, await getExternalStorageDirectory(), artwork));
          }
        } catch (error) {
          _report('无法导入旧版偏好，已保留原文件  $error');
        }
      }
      if (Platform.isAndroid && !_options.containsKey('restoreIgnoreConfig')) {
        final flags = await legacyRestorePreferences(support.parent);
        if (flags.isNotEmpty) _options['restoreIgnoreConfig'] = flags;
      }
      if (!mounted) return;
      final Map style = _options['readingStyle'] ?? const {};
      if (!_options.containsKey('fontSize') && !style.keys.any(
          (key) => !const {'volume', 'taps'}.contains(key))) {
        final configs = jsonDecode(await rootBundle.loadString('$_assets/defaultData/readConfig.json'));
        final defaults = androidSettings({'readConfig': configs});
        _options['fontSize'] = defaults['fontSize'];
        _options['readingStyle'] = {...defaults['readingStyle'] as Map, ...style};
      }
      if (!mounted) return;
      diagnostics.debug = _options['recordLog'] == true;
      await _language();
      if (!mounted) return;
      final image = File('${support.path}/welcome-$_period');
      for (final mode in ['day', 'night']) {
        _options['${mode}WelcomeImage'] = await File('${support.path}/welcome-$mode').exists();
      }
      final custom = _options['customWelcome'] != false && _options['${_period}WelcomeImage'] == true;
      if (!mounted) return;
      setState(() {
        _error = null;
        _background = custom ? image : null;
      });
      // A media button can create the Flutter engine before an activity has
      // attached a surface. It cannot wait for the welcome screen's frame.
      final mediaStart = Platform.isAndroid && WidgetsBinding.instance.lifecycleState == AppLifecycleState.detached &&
          _options['privacy'] == true && _options['readAloudByMediaButton'] == true;
      if (!mediaStart) {
        await WidgetsBinding.instance.endOfFrame;
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      if (!mounted) return;
      setState(() => _welcoming = false);
      final firstOpen = _options['privacy'] != true;
      if (firstOpen) {
        final title = _label('privacy_policy', '用户隐私与协议');
        final refuse = _label('refuse', '拒绝');
        final accept = _label('agree', '同意');
        final content = await rootBundle.loadString('$_assets/privacyPolicy.md');
        if (!mounted) return;
        final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          barrierColor: const Color(0x99000000),
          builder: (dialog) => readerAlert(_colors, title, Text(content.trimRight()), [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(refuse)),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(accept)),
          ], opening: true),
        );
        if (!mounted) return;
        if (accepted != true) {
          await SystemNavigator.pop();
          return;
        }
        await _save('privacy', true);
      }
      _directory = Directory('${Platform.isAndroid ? support.parent.path : support.path}/databases');
      final store = await Library.open(_directory.path, appLanguages[_options['language']]?.toString() ?? Platform.localeName);
      if (!mounted) {
        await store.close();
        return;
      }
      unawaited(cleanMedia(store).catchError(_report));
      unawaited(cleanMangaCache(store, retain: _options['imageRetainNum'] ?? 0,
          ahead: _options['readingStyle']?['preDownloadNum'] ?? 10).catchError(_report));
      unawaited(store.clearExpired(DateTime.now(), search: _options['autoClearExpired'] != false).catchError(_report));
      _library = store;
      if (!_options.containsKey('coverRule')) {
        final rule = coverRuleFields(await store.legacyCoverRule());
        if (!mounted) return;
        if (rule != null) await _save('coverRule', rule);
        if (!mounted) return;
      }
      _applyPreferences();
      if (await installSpeechDefaults(db, _options['httpTtsVersion']) case final version?) {
        if (!mounted) return;
        await _save('httpTtsVersion', version);
        if (!mounted) return;
      }
      if (_options['defaultFeeds'] != true) {
        final data = await rootBundle.loadString('$_assets/defaultData/rssSources.json');
        await db.importSources(true, false, (jsonDecode(data) as List).cast<Map>());
        if (!mounted) return;
        await _save('defaultFeeds', true);
        if (!mounted) return;
      }
      if (_options['defaultToc'] != true) {
        await db.seedToc();
        if (!mounted) return;
        await _save('defaultToc', true);
        if (!mounted) return;
      }
      if (_options['defaultDict'] != true) {
        final existing = await db.rules('dictRules');
        if (existing.isEmpty) {
          final rules = jsonDecode(await rootBundle.loadString(_dictRules)) as List;
          await db.importRules('dictRule', rules.cast<Map>());
        }
        if (!mounted) return;
        await _save('defaultDict', true);
        if (!mounted) return;
      }
      _changes = db.changes.listen((tables) {
        if (!_reading &&
            !_importing &&
            _refreshing.isEmpty &&
            (tables.contains('books') || tables.contains('book_groups'))) {
          _reload();
        }
      });
      await _reload();
      if (firstOpen && mounted && _error == null) {
        await _showText(_label('help', '帮助'), 'web/help/md/appHelp.md');
        if (mounted) await editBackupPassword(context, _colors, firstOpen: true);
      }
      if (mounted && _error == null && await _listen()) return;
      if (mounted && _error == null) unawaited(_checkBackups());
      if (mounted && _error == null && _options['autoRefresh'] == true) {
        unawaited(_refreshShelf().catchError(_report));
      }
      if (mounted && _error == null && _options['defaultToRead'] == true) {
        final book = await db.lastRead();
        if (mounted && book != null) await _read(book['bookUrl']);
      }
    } catch (error) {
      await _intents?.cancel();
      await _changes?.cancel();
      await _library?.close();
      _library = null;
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _loadingBooks(List<String> urls, bool loading) => setState(() {
    if (loading) {
      _refreshing.addAll(urls);
    } else {
      _refreshing.removeAll(urls);
    }
  });

  Future<void> _reload() async {
    final request = ++_request;
    try {
      var groups = await db.groups();
      if (!mounted || request != _request) return;
      if (groups.isEmpty && !_folders) {
        final all = (await db.groups(all: true)).where((g) => g['groupId'] == -1).firstOrNull;
        if (!mounted || request != _request) return;
        if (all != null && all['show'] != 1) {
          await db.showGroup(all, true);
          groups = await db.groups();
          if (!mounted || request != _request) return;
        }
      }
      _options['group'] = visibleShelfGroup(groups, _options);
      if (!_folders && groups.isNotEmpty) {
        _options['saveTabPosition'] = groups.indexWhere((g) => g['groupId'] == _group);
      }
      final items = await db.shelf({
        'group': _group,
        'sort': _groupSort(groups),
        'folders': _folders,
        'showTime': _options['time'] == true,
        'showUnread': _options['unread'] != false,
      });
      if (!mounted || request != _request) return;
      setState(() {
        _error = null;
        _groups = groups;
        _items = [
          if (_root)
            for (final g in groups)
              if (g['groupId'] != -100) {'folder': g['groupId'], 'name': g['groupName'], 'cover': g['cover']},
          ...items,
        ];
      });
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error.toString());
    }
  }

  Future<bool> _importArchive(Future<void> Function(String) save, {
    Map<int, String> groups = const {}, String? charset, String? archiveName,
    Future<void> Function(File)? onImported,
  }) async {
    final parent = await Directory('${_directory.path}/books').create(recursive: true);
    final temp = await parent.createTemp();
    try {
      final path = '${temp.path}/archive';
      await save(path);
      final entries = await db.unpack(path);
      if (entries.isEmpty) throw const FormatException('压缩包内没有可导入的电子书');
      if (!mounted || !await _confirm('导入压缩包内的 ${entries.length} 本书？')) return false;
      var added = false;
      for (final row in entries) {
        if (!mounted) return added;
        try {
          await importPrivateBook(db, _directory, row[1], (target) async {
            await File('${temp.path}/entries/${row[0]}').copy(target);
          }, groups: groups, charset: charset, archiveName: archiveName);
          added = true;
        } catch (error) {
          _report('${row[1]}  $error');
        }
      }
      if (added && mounted) await onImported?.call(File(path));
      return added;
    } finally {
      await temp.delete(recursive: true);
    }
  }

  void _setImporting(bool value) => setState(() => _importing = value);

  Future<void> _import() async {
    if (_importing) return;
    _setImporting(true);
    try {
      final current = _group;
      final folder = savedBookFolder(_options['importBookPath']) ?? _bookFolder;
      await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => LocalBookImport(
        db: db, directory: _directory, colors: _colors,
        folder: folder,
        save: (key, value) => _save(key, value, report: false),
        open: _read,
        initialGroups: {
          for (final group in _groups)
            if (_userGroup(current) && group['groupId'] == current) current: group['groupName'] as String,
        },
        pickGroups: (mask) async {
          final picked = await _pickGroups(mask);
          if (picked == null) return null;
          return {
            for (final group in picked.$1)
              if (picked.$2 & (group['groupId'] as int) != 0) group['groupId'] as int: group['groupName'] as String,
          };
        },
        archive: (name, save, groups, charset) => _importArchive(save, groups: groups, charset: charset, archiveName: name),
      )));
    } catch (error) {
      _report(error);
    } finally {
      if (mounted) {
        _setImporting(false);
        await _reload();
      }
    }
  }

  Future<void> _syncBook(String url, {required bool opening}) async {
    try {
      await syncSavedBook(db, url, opening: opening, confirm: (chapter, position) async {
        if (!mounted) return false;
        return _confirm('远端进度在「$chapter」位置 $position，比本地更靠前。使用远端进度继续阅读？');
      });
    } catch (error) {
      _report('自动同步失败，继续使用本地进度  $error');
    }
  }

  Future<void> _updateDirectory(Map book) => updateOnlineDirectory(db, book);

  Future<void> _showPlayback() async {
    bool available() => mounted && _library != null && !_reading && !_importing && !_handling;
    if (!available()) return;
    if (_readerPlayback.backgroundUrl case final url?) return _read(url);
    final session = await activePlayback(db);
    if (session == null || !available()) return;
    await _read(session.url, returnToPlayback: session.active);
  }

  Future<void> _readFromMedia() async {
    if (!mounted || _library == null || _mediaOpening || _reading || _importing) return;
    _mediaOpening = true;
    try {
      final last = await db.lastRead();
      if (!mounted || last == null || _reading || _importing || !_mediaButtons.enabled) return;
      final String url = last['bookUrl'];
      if (readerTarget(last['type'], true) == 2 || url.toLowerCase().endsWith('.pdf')) return;
      // Re-linking a missing original requires a visible file picker.
      if (last['origin'] == 'loc_book' && !url.startsWith('${_directory.path}/books/')) return;
      await _read(url, startReading: true);
    } catch (error) {
      _report(error);
    } finally {
      _mediaOpening = false;
    }
  }

  Future<void> _read(String original, {int? chapter, int? position, int? bookmarkTime, Future<void> Function()? keepPreview,
      ValueChanged<String>? changed, bool startReading = false, bool Function()? returnToPlayback}) async {
    if (!mounted) return;
    if (_reading) return;
    final preview = keepPreview != null;
    _reading = true;
    try {
      var url = original;
      final resumeSpeech = _readerPlayback.backgroundUrl == url && chapter == null &&
          position == null && bookmarkTime == null && !preview && returnToPlayback == null;
      if (!resumeSpeech && returnToPlayback == null && !url.startsWith('${_directory.path}/books/')) {
        final old = await db.book(url);
        if (!mounted) return;
        if (old != null && savedWebFile(old)) {
          final path = await importSavedWebFile(context, db, old, bookFolder: _webBookFolder, colors: _colors);
          if (path == null || !mounted) return;
          url = path;
          changed?.call(path);
        } else if (old?['origin'] == 'loc_book') {
          final file = await openFile(
            confirmButtonText: '关联原文件',
            acceptedTypeGroups: [const XTypeGroup(label: '电子书', extensions: bookExtensions)],
          );
          if (file == null || !mounted) return;
          if (!await _confirm('将「${file.name}」关联到《${old!['name']}》？请确认是原文件。将重新生成目录，按章节名或序号匹配阅读进度和书签。')) return;
          if (!mounted) return;
          url = await importPrivateBook(db, _directory, file.name, file.saveTo, previous: old);
        }
      }
      if (!resumeSpeech && returnToPlayback == null && !preview && !startReading &&
          chapter == null && position == null && bookmarkTime == null) {
        await _syncBook(url, opening: true);
      }
      if (!mounted) return;
      final book = await db.book(url);
      if (book == null) throw const FormatException('书籍已删除');
      // The list shows Android PDF chapters. Relinking a file may also move a
      // bookmark, so read its current database position after resolving the book.
      if (bookmarkTime != null) {
        final mark = (await db.marks(book)).where((row) => row['time'] == bookmarkTime).firstOrNull;
        if (mark == null) throw const FormatException('书签已变更，请重新选择');
        chapter = mark['chapterIndex'];
        position = mark['chapterPos'];
      }
      if (!mounted) return;
      int target(Map row) => readerTarget(row['type'], _options['showMangaUi'] != false);
      if (returnToPlayback != null && (target(book) != 1 || !returnToPlayback())) return;
      if (!resumeSpeech || target(book) != 0) await _readerPlayback.stop();
      if (!mounted) return;
      final media = ValueNotifier(target(book));
      late final MaterialPageRoute<void> route;
      void switched(String next) {
        url = next;
        changed?.call(next);
      }

      Future<bool> updateReader(Map latest) async {
        final type = target(latest);
        if (media.value == type) return false;
        chapter = position = null;
        media.value = type;
        await WidgetsBinding.instance.endOfFrame;
        return true;
      }

      Future<String?> switchBook(Map current, [SourcePick? chosen]) async {
        final row = current['bookUrl'] == url ? current : await db.book(url);
        if (!mounted || row == null) return null;
        final next = await _changeSource(row, reading: true, chosen: chosen);
        if (next == null) return null;
        switched(next);
        final latest = await db.book(next);
        if (latest != null) await updateReader(latest);
        return next;
      }

      Future<String?> recover(Map current) async {
        bool live() => mounted && route.isCurrent && url == current['bookUrl'];
        if (_options['readingStyle']?['autoChangeSource'] == false || !live()) return null;
        // Never throw away offline chapters or custom book data in the background.
        if ((await db.cachedPages(url)).isNotEmpty || (await db.mediaList(url)).isNotEmpty ||
            !const [null, '', '{}'].contains(current['variable']) || await db.hasChapterEdits(url)) {
          return null;
        }
        if (!live()) return null;
        _report(_label('source_auto_changing', '正在自动换源'));
        final pick = await automaticSource(db, current, live);
        if (!live()) return null;
        if (pick == null) {
          _report('自动换源失败\n没有合适书源');
          return null;
        }
        await db.switchOnline(current, pick.book, pick.chapters, pick.source['lastUpdateTime']);
        switched(pick.book['bookUrl']);
        return url;
      }

      final ReaderDetails? details = preview ? null : () async {
        final current = await db.book(url);
        if (!mounted || current == null) return null;
        (int, int)? jump;
        await _showInfo(saved: current, savedAction: (row, action) async {
          final next = await _bookAction(row, action, resume: (position) {
            jump = position;
            Navigator.pop(context);
          });
          if (next != null) switched(next);
          return next;
        });
        final latest = await db.book(url);
        if (latest == null || await updateReader(latest)) return null;
        return (url: url, jump: jump);
      };
      Widget reader(int type) {
        final Widget page;
        if (type == 1) {
          page = LibraryAudio(library: db, url: url, chapter: chapter, position: position, colors: _colors, autoPlay: startReading,
              onBookSource: switchBook, saveAudio: _save, returnToPlayback: returnToPlayback,
              useDefaultCover: _options['useDefaultCover'] == true);
        } else if (type == 2) {
          page = LibraryManga(
            library: db,
            inBookshelf: !preview,
            url: url,
            onInfo: details,
            onBookSource: switchBook,
            onMissingSource: recover,
            chapter: chapter,
            position: position,
            flags: _options['mangaFlags'] ?? defaultMangaFlags,
            colors: _colors,
            settings: _options,
            save: _save,
            onFlags: (value) => _save('mangaFlags', value),
          );
        } else {
          final ink = displayMode(_options) == '3';
          page = _readerPlayback.view(LibraryReader(
            library: db,
            url: url,
            playback: _readerPlayback,
            inBookshelf: !preview,
            onIdleBackup: preview ? null : _autoBackup,
            onInfo: details,
            chapter: chapter,
            position: position,
            recordTime: _options['record'] != false,
            antiAlias: _options['antiAlias'] == true,
            saveAudio: _save,
            onImportSpeech: (action) => _importRules(action, 4),
            mediaButtons: _mediaButtons,
            cachedCover: _cachedCover,
            startReading: startReading,
            replaceEnableDefault: db.replaceEnableDefault,
            fontSize: (_options['fontSize'] as num?)?.toDouble() ?? 20,
            onFontSize: (size) => _save('fontSize', size),
            style: readerAnimations(_options['readingStyle'] ?? const {}, ink),
            onStyle: (settings) => _save('readingStyle', readerAnimations(settings, ink)),
            ink: ink,
            dark: _period == 'night',
            onDark: (dark) => _save('themeMode', dark ? '2' : '1'),
            onRules: () => _rules(0),
            onChapterSource: (current, chapter) async {
              final selection = await _pickSource(current, chapter: chapter, reading: true);
              if (!mounted || selection == null) return null;
              if (selection.content != null) return (url: url, content: selection.content);
              // Deleting the active source can replace the book instead of one chapter.
              final next = await switchBook(current, selection);
              return next == null ? null : (url: next, content: null);
            },
            onUpdateDirectory: _updateDirectory,
            onHelp: () => _showText(_label('help', '帮助'), 'web/help/md/readMenuHelp.md'),
            onBookSource: book['origin'] == 'loc_book' ? null : switchBook,
            onMissingSource: recover,
            onTocRule: (rule) => readerDialog<String>(
              context: context,
              builder: (_) => FractionallySizedBox(
                widthFactor: .9, heightFactor: .8,
                child: Dialog(
                  insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: ReaderTheme(
                    config: _colors,
                    child: LibraryRules(library: db, colors: _colors, initialTab: 1,
                        selectedRule: rule, importRules: _importRules, help: _ruleHelp),
                  ),
                ),
              ),
            ),
            onGridHelp: _options['readHelp'] == true ? null : () => _save('readHelp', true),
            onMenuHelp: () async {
              if (_options['readMenuHelp'] == true) return;
              await _showText(_label('help', '帮助'), 'web/help/md/readMenuHelp.md');
              if (mounted) await _save('readMenuHelp', true);
            },
          ));
        }
        return page;
      }
      route = MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: _settingsRevision,
          builder: (_, child) => ReaderTheme(config: _colors, child: child!),
          child: ValueListenableBuilder<int>(valueListenable: media, builder: (_, type, _) => reader(type)),
        ),
      );
      _readerPlayback.show();
      final reading = Navigator.push<void>(context, route);
      if (startReading && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        WidgetsBinding.instance.scheduleWarmUpFrame();
      }
      if (keepPreview != null && _options['showAddToShelfAlert'] != false) {
        attachPreviewPrompt(route, book['name'], keepPreview, _colors);
      }
      await reading;
      await route.completed;
      final saveBackup = !kDebugMode && !preview && media.value != 1;
      media.dispose();
      if (mounted && !preview && _readerPlayback.backgroundUrl == null && await db.book(url) != null) {
        await _syncBook(url, opening: false);
      }
      if (mounted && saveBackup) unawaited(_autoBackup());
    } catch (error) {
      _report(error);
    } finally {
      _reading = false;
      if (mounted) await _reload();
    }
  }

  Future<Uint8List>? _cachedCover(Map book) {
    if (_options['useDefaultCover'] == true) return null;
    final path = bookCoverPath(book);
    final key = path == null || path.isEmpty ? book['bookUrl'] : path;
    return _covers[(book['origin'], key)];
  }

  Future<Uint8List>? _loadCover(Map book) => _coverBytes(bookCoverPath(book), book['origin'], book['bookUrl']);

  Future<(int, int)?> _offline(Map book) => Navigator.push<(int, int)>(
      context,
      MaterialPageRoute(
        builder: (_) => ReaderTheme(
          config: _colors,
          child: OfflineBook(library: db, book: book, style: _options['readingStyle'] ?? const {},
              ink: displayMode(_options) == '3', loadCover: _loadCover, save: _save),
        ),
      ),
    );

  Future<void> _info(String url) async {
    final book = await db.book(url);
    if (!mounted || book == null) return;
    return _showInfo(saved: book);
  }

  Future<String?> _editOrigin(String id) async {
    final row = await db.source(false, id);
    if (!mounted) return null;
    return editLibrarySource(context, db, false, row: row);
  }

  Future<String?> _bookAction(Map book, String choice, {ValueChanged<(int, int)?>? resume}) async {
    final String url = book['bookUrl'];
    final local = book['origin'] == 'loc_book';
    String? changed;
    Future<void> read([(int, int)? jump]) async {
      if (!mounted) return;
      if (resume != null) {
        resume(jump);
      } else {
        await _read(url, chapter: jump?.$1, position: jump?.$2, changed: (next) => changed = next);
      }
    }
    switch (choice) {
      case 'toc':
        if (!local && !await db.hasDirectory(url)) {
          if (!mounted) return null;
          await _updateDirectory(book);
          book = await db.book(url) ?? (throw const FormatException('书籍已删除'));
        }
        final chapters = await db.readingDirectory(book);
        if (!mounted) return null;
        if (chapters.isEmpty) throw const FormatException('目录为空');
        final jump = await chooseChapter(context, db, book, chapters, book['durChapterIndex'],
            showWords: _options['readingStyle']?['tocCountWords'] ?? true,
            onWords: (value) => _save('readingStyle', {...?_options['readingStyle'] as Map?, 'tocCountWords': value}),
            useReplace: _options['readingStyle']?['tocUiUseReplace'] == true,
            onReplace: (value) => _save('readingStyle', {...?_options['readingStyle'] as Map?, 'tocUiUseReplace': value}));
        if (jump != null) await read(jump);
      case 'read':
        await read();
      case '置顶':
        await db.moveTop(url);
      case '上传 WebDav':
        final dav = await savedExportDav();
        try {
          final sent = await dav.uploadLocalBook(db, book, (name, folder) async =>
              mounted && await _confirm('将本地原文件「$name」上传到 $folder？同名文件不会覆盖。'));
          if (mounted && sent) _report('上传成功');
        } finally {
          dav.close();
        }
      case 'group':
        await _assign([book]);
      case '编辑书籍':
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => ReaderTheme(
              config: _colors,
              child: EditBookScreen(
                book: book,
                cover: (path, name, author) => _artwork(path, name, author, book['origin'], book['bookUrl']),
                pick: (local) => local ? _pickCover() : chooseCover(context, db, book, _colors, _bookCover),
                save: (draft) => db.editMetadata(book, draft),
              ),
            ),
          ),
        );
      case 'source':
        return _changeSource(book, reading: resume != null);
      case '允许更新':
        await db.updates([url], book['canUpdate'] != 1);
      case '媒体离线':
      case '离线、搜索与导出':
        final result = await _offline(book);
        if (result != null) await read(result);
      case '更新目录':
        await _updateDirectory(book);
        _report('目录已更新');
      case '清理缓存':
        if (await _confirm('清理《${book['name']}》的离线缓存？')) {
          await db.clearText(url);
          await cleanMedia(db);
          _report('已清理缓存');
        }
      case '删除提醒':
        await _save('bookInfoDeleteAlert', _options['bookInfoDeleteAlert'] == false);
      case 'shelf':
        if (!await _removeBooks([book], prompt: _options['bookInfoDeleteAlert'] != false)) return null;
    }
    return changed;
  }

  bool _userGroup(int id) => id > 0 || id == -9223372036854775808;

  Future<bool> _confirm(String message) async =>
      (await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确定')),
          ],
        ),
      )) ==
      true;

  Future<void> _editGroup([Map? group]) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (_) => GroupEditPanel(
        group: group, sorts: _sorts, canDelete: group != null && _userGroup(group['groupId']),
        pick: _pickCover,
        save: (name, sort, refresh, cover) => db.saveGroup(group, name, sort, refresh, cover),
      ),
    );
    if (mounted && remove == true && await _confirm('删除分组，保留组内书籍？')) {
      await db.removeGroup(group!);
    }
  }

  Future<void> _action(String method, [Object? value]) async {
    try {
      switch (method) {
        case 'read':
          await _read((value as Map)['key']);
        case 'info':
          await _info((value as Map)['key']);
        case 'folder':
          if (_scroll.hasClients) _scroll.jumpTo(0);
          await _save('group', value as int);
          await _reload();
        case 'tab':
          final id = (value as Map)['id'];
          final index = _groups.indexWhere((g) => g['groupId'] == id);
          if (index < 0) return;
          if (id == _group) {
            _report("${_groups[index]['groupName']}(${value['count']})");
            return;
          }
          if (_scroll.hasClients) _scroll.jumpTo(0);
          _options['saveTabPosition'] = index;
          await _save('group', id);
          await _reload();
        case 'editFolder':
          await _editGroup(_groups.singleWhere((g) => g['groupId'] == value));
        case 'refresh':
          await _refreshShelf();
        case 'item':
          switch (value) {
            case 0:
              await _search();
            case 1:
              await _import();
            case 2:
              await _backup(remote: true);
            case 3:
              await _shelfSettings();
            case 4:
              await _addByUrl();
            case 5:
              await Navigator.push<void>(context, MaterialPageRoute(
                builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
              ));
            case 6:
              await _manageBooks();
            case 7:
              await _manageGroups();
            case 8:
              await _refreshShelf();
            case 12:
              await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ReaderTheme(
                config: _colors,
                child: CacheScreen(db: db, groups: _groups, group: _group, sort: _sort,
                    open: _offline, refresh: _updateDirectory, save: _save, loadCover: _loadCover),
              )));
            case 10:
              await _pickList();
            case 11:
              await _exportList();
          }
      }
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _sourceHelp(bool rss) =>
      _showText(_label('help', '帮助'), 'web/help/md/SourceM${rss ? 'Rss' : 'Book'}Help.md');

  Future<void> _configureSourceChecks() async {
    final colors = _colors;
    final options = await showDialog<Map>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (dialog) => ReaderTheme(config: colors, child: Dialog(
        shape: const RoundedRectangleBorder(),
        constraints: const BoxConstraints(),
        insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(dialog).width * .05),
        child: CheckSourcePanel(
          initial: db.checkOptions, colors: colors,
          submit: (options) => Navigator.pop(dialog, options),
        ),
      )),
    );
    if (options != null && mounted) await _save('checkSource', options);
  }

  Future<void> _searchInSource(String url) async {
    await _save('changeSource', SearchScope(url: url).save(_options['changeSource'] ?? const {}), report: false);
    if (mounted) await _search();
  }

  void _showSourceChecks() {
    if (!mounted || _library == null || _reading || _importing || _handling || ModalRoute.of(context)?.isCurrent != true) return;
    unawaited(_manageSources());
  }

  Future<void> _manageSources() => _pushWithHelp(MaterialPageRoute(
    builder: (_) => ReaderTheme(config: _colors, child: LibrarySources(
      help: _sourceHelp, importLink: _handle, importJson: _importJson, library: db, colors: _colors, read: _read, manage: true,
      configureChecks: _configureSourceChecks, searchSource: _searchInSource, showChecks: _showSourceChecks,
    )),
  ), 'bookSourceHelpVersion', 'web/help/md/SourceMBookHelp.md');

  Future<void> _onlineInfo(List<(Map, Map)> matches) async {
    final row = matches.first.$2;
    if (!mounted) return;
    final saved = await db.book(row['bookUrl']) ??
        (row['name'].isEmpty ? null : await db.named(row['name'], row['author'] ?? ''));
    if (!mounted) return;
    if (saved != null && (saved['type'] as int) & 1024 == 0) return _showInfo(saved: saved);
    await _showInfo(matches: matches);
  }

  Widget _bookCover(Map item, {bool background = false}) => _artwork(bookCoverPath(item),
      item['name'], item['author'] ?? '', item['origin'], item['bookUrl'], background: background);

  Future<Uri?> _webBookFolder() async {
    if (_bookFolder case final folder?) return folder;
    final folder = await _chooseBookFolder();
    if (folder != null && mounted) await _save('defaultBookTreeUri', folder.toString());
    // The first grant only remembers the destination. Let the user choose the file again.
    return null;
  }

  Future<void> _showInfo({Map? saved, List<(Map, Map)> matches = const [],
      bool linkPreview = false, Future<String?> Function(Map, String)? savedAction}) async {
    final groups = saved == null ? const <Map>[] : await db.groups(all: true);
    if (!mounted) return;
    final rule = coverRuleFields(_options['coverRule']);
    await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => ReaderTheme(config: _colors, child: LibraryBookInfo(
        library: db, matches: matches, saved: saved, groups: groups, linkPreview: linkPreview,
        findCover: rule == null || !rule['enable'] || _options['useDefaultCover'] == true ? null : (name) async {
          if (!await canLoadCover(db.coverOnlyWifi)) return '';
          return lookupCover(rule['searchUrl'], rule['coverRule'], name);
        },
        bookFolder: _webBookFolder,
        deleteAlert: _options['bookInfoDeleteAlert'] != false,
        hasToc: saved == null || saved['origin'] != 'loc_book' || saved['bookUrl'].startsWith('${_directory.path}/books/'),
        colors: {..._colors, 'bottom': _colors['bottom'] ?? _colors['background']},
        ink: displayMode(_options) == '3',
        search: _search, read: _read, editOrigin: _editOrigin, savedAction: savedAction ?? _bookAction, pickGroups: _pickGroups,
        cover: _bookCover, pickSource: _pickSource,
        loadCover: _loadCover,
      )),
    ));
  }

  Future<void> _search([String term = '']) => Navigator.push<void>(context, MaterialPageRoute(
    builder: (_) => ReaderTheme(config: _colors, child: OnlineSearch(
      library: db, read: _info, term: term, colors: _colors, openBook: _onlineInfo, manageSources: _manageSources,
      scope: SearchScope.saved(_options['changeSource'] ?? const {}),
      saveScope: (scope) => _save('changeSource', scope.save(_options['changeSource'] ?? const {})),
      setPrecision: (value) => _save('precisionSearch', value),
      cover: _bookCover,
    )),
  ));

  Widget _shelf(Map theme) => ShelfView(
    data: {
      'items': _items ?? const [],
      'layout': _layout,
      'fast': _options['fast'] == true,
      'refresh': _groups.where((g) => g['groupId'] == _group).firstOrNull?['enableRefresh'] != 0,
      'group': _group,
      'folderTitle': _folders && !_root
          ? (_groups.where((g) => g['groupId'] == _group).firstOrNull?['groupName'] ?? '')
          : '',
      'position': _groups.indexWhere((row) => row['groupId'] == _group).clamp(0, _groups.length),
      'tabs': [
        if (_items != null && !_folders)
          for (final row in _groups) {'id': row['groupId'], 'name': row['groupName']},
      ],
    },
    scroll: _scroll,
    loading: _refreshing,
    invoke: _action,
    onNextPage: () => _pages.jumpToPage(1),
    cover: (item) => item['folder'] != null
        ? GroupCover(item['cover'])
        : _artwork(item['cover'], item['name'], item['author'], item['origin'], item['key']),
    config: {
      ...theme,
      'search': 0,
      'icons': const {
        8: 'refresh_black_24dp', 1: 'add', 2: 'add', 4: 'add_online', 6: 'arrange', 12: 'download_line',
        7: 'groups', 3: 'view_quilt', 11: 'export', 10: 'import', 5: 'cfg_about',
      },
      'labels': {
        'empty': _items == null ? '' : _label('bookshelf_empty', '书架还空着，先去搜索书籍或从发现里添加吧！'),
        'title': _items == null ? '' : _label('bookshelf', '书架'),
        'search': _label('search', '搜索'),
        'more': _label('more_options', '更多选项'),
        'cover': _label('img_cover', '封面'),
      },
      'actions': {
        8: _label('update_toc', '更新目录'),
        1: _label('book_local', '添加本地'),
        2: _label('add_remote_book', '远程书籍'),
        4: _label('add_url', '添加网址'),
        6: _label('bookshelf_management', '书架管理'),
        12: _label('cache_export', '缓存/导出'),
        7: _label('group_manage', '分组管理'),
        3: _label('bookshelf_layout', '书架布局'),
        11: _label('export_bookshelf', '导出书单'),
        10: _label('import_bookshelf', '导入书单'),
        5: _label('log', '日志'),
      },
    },
  );

  Future<void> _about() async {
    final dark = readerBrightness(Color(_colors['background']!)) == Brightness.dark;
    final palette = {
      ..._colors,
      'card': dark ? 0xff1c2233 : 0xffffffff,
      'pill': dark ? 0x10ffffff : 0x10000000,
      'secondary': dark ? 0xb3ffffff : 0xa6000000,
      'menuColor': readerBrightness(Color(_colors['primary']!)) == Brightness.dark ? 0xffffffff : 0xde000000,
    };
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (route) => AboutScreen(
          config: {
            ...palette,
            'version': _installed,
            'labels': {
              'title': _label('about', '关于'),
              'name': _label('app_name', '趣读'),
              'description': _label('about_description', '趣读 Flutter 与 Rust 独立版，基于 FunRead 1.3.1'),
              'license': 'GPL-3.0',
              'check_update': _label('check_update', '检查更新'),
              'checking': _label('about_checking_update', '检查中…'),
              'update_log': _label('update_log', '更新日志'),
              'share': _label('share', '分享'),
              'scoring': _label('about_project_home', '项目主页'),
            },
            'rows': [
              {'title': _label('about_section_project', '项目信息')},
              {'key': 'project', 'title': _label('about_project_home', '项目主页'),
                'description': _project.substring('https://'.length)},
              {'key': 'releases', 'title': _label('about_releases_page', '发布页面'),
                'description': _label('about_releases_summary', '查看历史版本与离线安装包')},
              {'key': 'contributors', 'title': _label('contributors', '开发人员'),
                'description': _label('contributors_summary', '详情请在 GitHub 中查看')},
              {'key': 'baseline', 'title': 'Flutter 版迁移基线', 'description': 'FunRead v1.3.1'},
              {'title': _label('about_section_diagnostics', '诊断与日志')},
              {'key': 'crash_log', 'title': _label('crash_log', '崩溃日志')},
              {'key': 'save_log', 'title': _label('save_log', '保存日志')},
              {'key': 'log', 'title': _label('log', '日志')},
              {'key': 'issues', 'title': '问题反馈'},
              {'title': _label('about_section_legal', '关于与协议')},
              {'key': 'privacy', 'title': _label('privacy_policy', '隐私政策')},
              {'key': 'license', 'title': _label('license', '开源许可')},
              {'key': 'disclaimer', 'title': _label('disclaimer', '免责声明')},
              {'key': 'licenses', 'title': '第三方开源许可'},
              {'key': 'help', 'title': '使用帮助'},
            ],
          },
          invoke: (key) async {
            Future<void> link(String url) => openWeb(route, db, 'FunRead', url);
            switch (key) {
              case 'help':
                await _showText('帮助', 'web/help/md/appHelp.md');
              case 'privacy':
                await _showText('隐私政策', 'privacyPolicy.md');
              case 'license':
                await _showText(_label('license', '开源许可'), 'LICENSE.md');
              case 'disclaimer':
                await _showText(_label('disclaimer', '免责声明'), 'disclaimer.md');
              case 'licenses':
                showLicensePage(context: route, applicationName: 'FunRead');
              case 'share':
                await SharePlus.instance.share(ShareParams(
                  title: _label('app_name', '趣读'),
                  text: _label('app_share_description', '$_project/releases')
                      .replaceAll('https://github.com/farfarfun-read/funread-app/releases', '$_project/releases'),
                ));
              case 'save_log':
                if (diagnostics.events.isEmpty && diagnostics.crashes.isEmpty) {
                  _report('没有可保存的日志');
                  return;
                }
                final directory = await backupDirectory();
                final archive = await diagnosticArchive(diagnostics.events.join('\n\n'), diagnostics.crashes.join('\n\n'));
                final stage = await directory.createTemp('.saving-');
                try {
                  final file = await File('${stage.path}/logs.zip').writeAsBytes(archive, flush: true);
                  await file.rename('${directory.path}/logs.zip');
                  _report('日志已保存至备份目录 FunReadBackups/logs.zip');
                } finally {
                  await stage.delete(recursive: true);
                }
              case 'log' || 'crash_log':
                await Navigator.push<void>(route, MaterialPageRoute(
                  builder: (_) => DiagnosticLog(crash: key == 'crash_log', log: diagnostics),
                ));
              case 'issues':
                await link('$_project/issues');
              case 'contributors':
                await link('$_project/graphs/contributors');
              case 'baseline':
                await link('https://github.com/farfarfun-read/funread-app/tree/2c7cffd');
              case 'update_log':
                await _showText(_label('update_log', '更新日志'), 'updateLog.md');
              case 'releases':
                await link('$_project/releases');
              case 'check_update':
                final release = await _latestRelease().timeout(const Duration(seconds: 20));
                if (!route.mounted) return;
                final update = readerUpdate(release, _installed, Abi.current());
                if (update == null) {
                  _report('已是最新版本（当前 $_installed，最新 ${release['tag_name']}）');
                  return;
                }
                var height = 475;
                await showDialog<void>(
                  context: route,
                  builder: (dialog) => StatefulBuilder(builder: (_, resize) => Dialog(
                    insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(dialog).width * .05),
                    shape: const RoundedRectangleBorder(),
                    child: SizedBox(
                      height: height.toDouble(),
                      child: UpdatePanel(
                        resize: (value) { if (dialog.mounted) resize(() => height = value); },
                        config: {
                          ...palette,
                          'title': update.tag,
                          'content': update.notes,
                          'labels': {
                            'page': _label('about_open_release_page', '前往发布页'),
                            'download': _label('action_download', '下载'),
                            if (update.apk != null) 'now': _label('about_download_now', '立即下载'),
                          },
                        },
                        link: link,
                        open: (download) async {
                          try {
                            await openAndroidPage(Uri.parse(download ? update.apk! : update.page));
                            if (dialog.mounted) Navigator.pop(dialog);
                          } catch (error) {
                            _report(error);
                          }
                        },
                      ),
                    ),
                  )),
                );
              default:
                await link(_project);
            }
          },
        ),
      ),
    );
  }

  Future<void> _pushWithHelp(MaterialPageRoute<void> route, String key, String file, {bool enabled = true}) async {
    final closed = Navigator.push(context, route);
    if (enabled && _options[key] != 1) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && route.isCurrent) {
        try {
          await _showText(_label('help', '帮助'), file, owner: route);
          if (mounted && route.isCurrent) await _save(key, 1);
        } catch (error) {
          _report(error);
        }
      }
    }
    return closed;
  }

  Future<void> _showText(String title, String file, {Route<void>? owner}) async {
    final text = await rootBundle.loadString('$_assets/$file');
    if (!mounted || owner?.isCurrent == false) return;
    await readerTextDialog(context, _colors, title, text,
      close: _label('close', '关闭'),
      help: file.startsWith('web/help/md/') || file == 'backupHelp.md',
      link: (dialog, url) => openWeb(dialog, db, title, url),
    );
  }

  Future<void> _records({bool bookmarks = false}) async {
    Future<void> open(String title, [Map? mark]) async {
      final book = await db.named(title, mark?['bookAuthor']);
      if (!mounted) return;
      if (book == null && mark == null) return _search(title);
      if (book == null) throw FormatException('书架中未找到《$title》');
      await _read(book['bookUrl'], bookmarkTime: mark?['time']);
    }

    final page = bookmarks
        ? BookmarksScreen(
            background: Color(_colors['background']!),
            load: db.allBookmarks,
            open: (row) => open(row['bookName'], row),
            write: bookmarkWriter(db),
            export: (rows, format) => exportBookmarks(context, rows, format),
          )
        : RecordsScreen(
            config: {
              ..._colors,
              'sort': _options['recordSort'] ?? 0,
              'enabled': _options['record'] != false,
              'labels': {
                'total': _label('all_read_time', '总阅读时间'),
                'time': _label('reading_time_tag', '阅读时长:'),
                'date': _label('last_read_time_tag', '最后阅读时间:'),
                'sort': _label('sort', '排序'),
                'byName': _label('sort_by_name', '名称排序'),
                'byTime': _label('reading_time_sort', '阅读时长排序'),
                'byDate': _label('last_read_time_sort', '阅读时间排序'),
                'search': _label('search', '搜索'),
                'clear': _label('clear', '清除'),
                'yes': _label('yes', '是'),
                'no': _label('no', '否'),
                'delete': _label('delete', '删除'),
                'confirm': _label('sure_del', '是否确认删除？'),
                'confirmName': _label('sure_del_any', '是否确认删除 %s？'),
                'enable': _label('enable_record', '开启记录'),
                'retry': _label('retry', '重试'),
              },
            },
            load: db.records,
            open: open,
            remove: (name) => name == null ? db.clearRecords() : db.removeRecord(name),
            onSort: (value) => _save('recordSort', value),
            enable: (value) => _save('record', value),
          );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ReaderTheme(config: _colors, child: page),
      ),
    );
  }

  Future<void> _autoBackup() => _dailyBackup ??= _saveDailyBackup().whenComplete(() => _dailyBackup = null);

  Future<void> _saveDailyBackup() async {
    if (!mounted || !Platform.isAndroid || _library == null || _importing || _web != null) return;
    try {
      final saved = await automaticBackup(db, _options, DateTime.now());
      if (mounted && saved != null && saved > (_options['lastBackup'] as int? ?? 0)) {
        await _save('lastBackup', saved, report: false);
      }
    } catch (error, stack) {
      diagnostics.record('自动备份', error, stack);
    }
  }

  Future<void> _checkBackups() async {
    try {
      final newer = await pendingBackup(_options['lastBackup'] as int? ?? 0,
          enabled: _options['autoCheckNewBackup'] != false);
      if (!mounted || newer == null || _options['autoCheckNewBackup'] == false || _web != null || _reading || _importing ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      await _save('lastBackup', newer.modified);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final restore = await _confirm('WebDAV 有更新的备份「${newer.name}」，是否恢复？\n'
          '将合并书架并按恢复忽略列表跳过相应内容。备份可能包含书源脚本，恢复设置会替换对应资源，请仅恢复可信文件。');
      if (mounted && restore) await _backup(checkedBackup: newer);
    } catch (error, stack) {
      diagnostics.record('检查新备份', error, stack);
    }
  }

  Future<void> _backup({bool remote = false, BackupCandidate? checkedBackup}) async {
    await _dailyBackup;
    if (!mounted) return;
    if (_web != null) {
      _report('请先关闭局域网 Web 服务，再备份或恢复');
      return;
    }
    if (remote && _bookFolder == null) {
      final text = await rootBundle.loadString('android/app/src/main/assets/storageHelp.md');
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => readerAlert(
          _colors, _label('select_book_folder', '选择保存书籍的文件夹'), Text(text),
          [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_label('cancel', '取消'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(MaterialLocalizations.of(dialog).okButtonLabel)),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      final folder = await _chooseBookFolder();
      if (!mounted || folder == null) return;
      await _save('defaultBookTreeUri', folder.toString(), report: false);
      if (!mounted) return;
    }
    await _pushWithHelp(
      MaterialPageRoute(
        builder: (_) => ReaderTheme(
          config: _colors,
          child: BackupScreen(
            remote: remote,
            checkedBackup: checkedBackup,
            openBook: _read,
            importArchive: _importArchive,
            backupHelp: () => _showText(_label('help', '帮助'), 'backupHelp.md'),
            bookHelp: () => _showText(_label('help', '帮助'), 'web/help/md/webDavBookHelp.md'),
            colors: _colors,
            library: db,
            directory: _directory,
            settings: _options,
            onSettings: (values) async {
              if (!mounted || values.isEmpty) return;
              if (values.length == 1 && const {'restoreIgnore', 'restoreIgnoreConfig'}.contains(values.keys.first)) {
                await _save(values.keys.first, values.values.first, report: false);
                return;
              }
              if (values.containsKey('night') && !values.containsKey('themeMode')) _options.remove('themeMode');
              if (values['changeSource'] case final Map restored) {
                values['changeSource'] = {...?_options['changeSource'] as Map?, ...restored};
              }
              if (values.containsKey('saveTabPosition') ||
                  values.containsKey('folders') && values['folders'] != _folders) {
                _options.remove('group');
              }
              _options.addAll(values);
              diagnostics.debug = _options['recordLog'] == true;
              if (values.containsKey('language') || values.containsKey('fontScale')) await _language();
              if (!mounted) return;
              await _save(values.keys.first, values.values.first);
              if (mounted) await _reload();
            },
          ),
        ),
      ),
      'backupHelpVersion', 'backupHelp.md', enabled: !remote && checkedBackup == null,
    );
    if (remote && mounted) await _reload();
  }

  Future<void> _defaultCover(String slot, {bool reset = false}) async {
    try {
      final target = File('${db.directoryPath}/$slot');
      if (reset) {
        if (await target.exists()) await target.delete();
        await FileImage(target).evict();
      } else {
        final file = await pickArtwork(context, _colors);
        if (file == null || !mounted) return;
        await saveArtwork(target, file);
      }
      if (mounted) await _save(slot, !reset);
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _chooseWelcome(String period, bool reset) async {
    try {
      final image = File('${_settings.parent.path}/welcome-$period');
      if (reset) {
        if (await image.exists()) await image.delete();
      } else {
        final selected = await pickArtwork(context, _colors);
        if (selected == null) return;
        await saveArtwork(image, selected);
      }
      await FileImage(image).evict();
      if (!mounted) return;
      if (reset) {
        _options['${period}Title'] = _options['${period}Logo'] = true;
      } else {
        _options['customWelcome'] = true;
      }
      await _save('${period}WelcomeImage', !reset);
      _report(reset ? '已恢复默认启动图' : '新图片将在下次启动时生效');
    } catch (error) {
      _report(error);
    }
  }

  Widget _launcherPreview(bool light, double size) => ClipOval(child: Image.asset(
    light ? 'assets/navigation/launcher_white.png' : 'assets/navigation/launcher_blue.png',
    width: size, height: size, excludeFromSemantics: true,
  ));

  static const _components = AndroidComponents();
  bool? _lightIcon, _processText;

  void _setProcessText(bool enabled) {
    try {
      _components.setEnabled(ReaderAlias.processText, enabled);
      _processText = enabled;
      _settingsRevision.value++;
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _launcherIcon() async {
    final current = _lightIcon;
    final light = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (dialog) => ReaderTheme(config: _colors, child: Dialog(
        constraints: const BoxConstraints(),
        insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(dialog).width * .1 + 16),
        backgroundColor: Color(_colors['background']!),
        shape: const RoundedRectangleBorder(),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AppBar(primary: false, automaticallyImplyLeading: false, title: Text(_label('change_icon', '切换图标'))),
          Flexible(child: SingleChildScrollView(child: Column(children: [
            for (final value in [false, true])
              ListTile(
                minTileHeight: 64, minLeadingWidth: 32, horizontalTitleGap: 10,
                leading: _launcherPreview(value, 32),
                title: Text(value ? '趣读白（浅色）' : '趣读蓝（默认）', maxLines: 1,
                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, color: Color(_colors['text']!))),
                trailing: Icon(current == value ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: Color(_colors[current == value ? 'accent' : 'secondary']!)),
                onTap: () => Navigator.pop(dialog, value),
              ),
          ]))),
        ]),
      )),
    );
    if (!mounted || light == null || light == current) return;
    try {
      _components.selectIcon(light);
      _lightIcon = light;
      _settingsRevision.value++;
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _subscriptions() => Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => RuleSubscriptionsScreen(
          colors: _colors,
          load: () => db.rules('ruleSubs'),
          changes: db.changes,
          move: db.moveSubscription,
          save: (row, name, url, type) async {
            final address = ruleSubscriptionTarget(url, type);
            if (url.trim() != row?['url'] && sensitiveSourceText(address.target) &&
                !await _confirm('订阅内容可能包含请求头、脚本或私有地址，将随书库备份保存。是否继续？')) {
              throw const FormatException('已取消保存');
            }
            if (!page.mounted) return;
            await db.saveSubscription(row, name, url, type, duplicate: _label('url_already', '此 URL 已订阅'));
          },
          delete: db.deleteSubscription,
          open: (row) async {
            final result = await readRuleSubscription(row, () => db.rules('ruleSubs'), sourceJson,
                confirmLink: (origin) async => page.mounted && await _confirm('从 $origin 下载订阅配置？请确认来源可信。'));
            if (!page.mounted || ModalRoute.of(page)?.isCurrent != true) return;
            await _importJson(result.data, expected: result.expected);
          },
        ),
      ),
    );

  Future<void> _ruleHelp(int tab) {
    final name = tab == 4 ? 'httpTTSHelp' : ['replaceRuleHelp', 'txtTocRuleHelp', 'dictRuleHelp'][tab];
    return _showText(_label('help', '帮助'), 'web/help/md/$name.md');
  }

  Future<void> _importRules(String action, int tab) async {
    final kind = switch (tab) {
      0 => 'replaceRule',
      1 => 'txtRule',
      2 => 'dictRule',
      4 => 'httpTts',
      _ => throw const FormatException('未知的规则类型'),
    };
    String? text;
    switch (action) {
      case 'defaults':
        text = await defaultRuleInput(kind);
      case 'file':
        final file = await pickJsonFile(context, _colors);
        if (file == null || !mounted) return;
        if (await file.length() > 8 << 20) throw const FormatException('规则文件超过 8 MB');
        text = await sharedJsonDocument(await file.readAsBytes());
      case 'scan':
        text = await scanText(context, _colors);
      case 'url':
        text = await networkImportDialog(context, kind, _colors);
      default:
        throw const FormatException('未知的导入方式');
    }
    if (!mounted || text == null || text.trim().isEmpty) return;
    await _importLinked(text, expected: kind);
  }

  Future<void> _rules([int? tab]) => Navigator.push<void>(context, MaterialPageRoute(
    builder: (_) => ReaderTheme(config: _colors,
        child: LibraryRules(library: db, colors: _colors, initialTab: tab, importRules: _importRules, help: _ruleHelp)),
  ));

  Future<void> _files() async {
    try {
      final external = await getExternalStorageDirectory();
      if (external == null) throw const FileSystemException('应用专属目录不可用');
      // Android creates the external cache directory when it is first requested.
      await getExternalCacheDirectories();
      final root = Directory(await external.parent.resolveSymbolicLinks());
      if (!mounted) return;
      final files = PrivateFiles(root, openAndroidFile, (name) => _confirm('永久删除「$name」？'));
      await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => FileManagerScreen(
        action: files.action,
        config: {
          ..._colors, 'card': _colors['background'],
          'hint': "${_label('screen', '筛选')} • ${_label('file_manage', '文件管理')}",
          'labels': {'clear': _label('clear', '清空'), 'delete': _label('delete', '删除')},
        },
      )));
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _webAddress() async {
    final service = _web;
    if (service == null) return;
    final action = await readerChoice(context, '', const ['复制地址', '浏览器打开'], colors: _colors);
    if (!mounted || _web != service || action == null) return;
    try {
      if (action == 0) {
        await Clipboard.setData(ClipboardData(text: service.address));
      } else {
        await openAndroidPage(Uri.parse(service.address));
      }
    } catch (error) {
      _report(error);
    }
  }

  Widget _profile({required bool transparent}) {
    final accent = Color(_colors['accent']!);
    Widget option(String asset, String title, String summary, VoidCallback tap) =>
        preferenceRow(_colors, title, summary, tap,
            leading: ImageIcon(AssetImage('assets/navigation/$asset.png'), color: accent));
    return Scaffold(
      backgroundColor: transparent ? Colors.transparent : Color(_colors['background']!),
      appBar: AppBar(
        title: Text(_label('my', '我的')),
        actions: [
          IconButton(tooltip: _label('help', '帮助'), onPressed: () => _showText('帮助', 'web/help/md/appHelp.md'), icon: const ImageIcon(AssetImage('assets/navigation/help.png'))),
        ],
      ),
      body: ListTileTheme(
        data: ListTileThemeData(
          minLeadingWidth: 24,
          minTileHeight: 67,
          horizontalTitleGap: 16,
          minVerticalPadding: 12,
          titleTextStyle: TextStyle(fontSize: 16, height: 1.5, leadingDistribution: ui.TextLeadingDistribution.even, color: Color(_colors['text']!)),
        ),
        child: ListView(key: const PageStorageKey('profile'), children: [
        option('cfg_source', _label('book_source_manage', '书源管理'),
            _label('book_source_manage_desc', '新建、导入、编辑或管理书源'), _manageSources),
        for (final (tab, asset, key, summary) in [
          (1, 'toc', 'txt_toc_rule', 'config_txt_toc_rule'),
          (0, 'cfg_replace', 'replace_purify', 'replace_purify_desc'),
          (2, 'translate', 'dict_rule', 'config_dict_rule'),
        ])
          option(asset, _label(key, ['替换净化', 'TXT 目录规则', '字典规则'][tab]),
              _label(summary, '规则管理'), () => _rules(tab)),
        _choice('themeMode', _label('theme_mode', '主题模式'), '0', {
          '0': _label('theme_mode_0', '跟随系统'), '1': _label('theme_mode_1', '亮色主题'),
          '2': _label('theme_mode_2', '暗色主题'), '3': _label('theme_mode_3', 'E-Ink(墨水屏)'),
        }, summary: _label('theme_mode_desc', '选择主题模式'),
          leading: ImageIcon(const AssetImage('assets/navigation/brightness.png'), color: accent)),
        preferenceSwitch(_colors, _label('web_service', '局域网 Web 服务'),
            _web?.address ?? _label('web_service_desc', '用浏览器写源或看书'), _web != null, (_) => _webPanel(),
            leading: ImageIcon(const AssetImage('assets/navigation/cfg_web.png'), color: accent),
            hold: _web == null ? null : _webAddress),
        _section(_label('setting', '设置')),
        option('cfg_backup', _label('backup_restore', '备份与恢复'),
            _label('web_dav_set_import_old', 'WebDAV 设置及备份恢复'), _backup),
        option('cfg_theme', _label('theme_setting', '应用主题'),
            _label('theme_setting_s', '与界面或颜色相关的一些设置'), () => _settingsPage('theme_setting')),
        option('cfg_other', _label('other_setting', '其它设置'),
            _label('other_setting_s', '与功能相关的一些设置'), () => _settingsPage('other_setting')),
        _section(_label('other', '其它')),
        option('bookmark', _label('bookmark', '书签'),
            _label('all_bookmark', '全部书签'), () => _records(bookmarks: true)),
        option('history', _label('read_record', '阅读记录'),
            _label('read_record_summary', '阅读时间记录'), () => _records()),
        if (Platform.isAndroid)
          option('folder_outline', _label('file_manage', '文件管理'),
              _label('file_manage_summary', '管理应用专属目录中的文件'), _files),
        option('cfg_about', "${_label('about', '关于')} FunRead", '', _about),
        option('exit', _label('exit', '退出'), '', () async {
          if (!kDebugMode) await _autoBackup();
          if (mounted) await SystemNavigator.pop();
        }),
        ListTile(leading: const Icon(Icons.qr_code_scanner), title: Text(_label('camera_scan', '扫一扫')), onTap: _scan),
        ListTile(leading: const Icon(Icons.subscriptions_outlined),
            title: Text(_label('rule_subscription', '规则订阅')), onTap: _subscriptions),
        ListTile(leading: const Icon(Icons.rule), title: const Text('规则管理'), onTap: _rules),
        ListTile(
          leading: const Icon(Icons.file_open_outlined),
          title: const Text('导入规则、来源、主题或排版'),
          onTap: () async {
            try {
              final file = await openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(label: '配置', extensions: ['json', 'txt', 'zip']),
                ],
              );
              if (file == null) return;
              if (file.name.toLowerCase().endsWith('.zip')) {
                if (await file.length() > 32 << 20) throw const FormatException('配置压缩包过大');
                await _importConfigArchive(await file.readAsBytes());
                return;
              }
              if (await file.length() > 8 << 20) throw const FormatException('配置过大');
              await _importJson(await file.readAsString());
            } catch (error) {
              _report(error);
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: Text(_label('privacy_policy', '隐私政策')),
          onTap: () => _showText('隐私政策', 'privacyPolicy.md'),
        ),
        ]),
      ),
    );
  }

  Future<void> _settingsPage(String page) {
    if (Platform.isAndroid) {
      try {
        if (page == 'theme_setting' && _components.supportsIcons) {
          _lightIcon = _components.enabled(ReaderAlias.lightIcon);
        } else if (page == 'other_setting') {
          _processText = _components.enabled(ReaderAlias.processText);
        }
      } catch (error) {
        _report(error);
      }
    }
    return Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => ListenableBuilder(
        listenable: _settingsRevision,
        builder: (pageContext, _) {
          final colors = _colors;
          return ReaderTheme(config: colors, child: Scaffold(
            backgroundColor: Color(colors['background']!),
            appBar: AppBar(title: Text(_label(page, page)), actions: [
              if (page == 'theme_setting') TextButton(
                onPressed: () => _setMode(_period == 'night' ? '1' : '2'),
                style: TextButton.styleFrom(
                  foregroundColor: readerBrightness(Color(colors['primary']!)) == Brightness.dark ? Colors.white : Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(_label('theme_mode', '主题模式')),
              ),
            ]),
            body: ListTileTheme(
              data: ListTileThemeData(
                minTileHeight: 66, minVerticalPadding: 10, horizontalTitleGap: 4,
                titleTextStyle: TextStyle(fontSize: 16, height: 1.5, letterSpacing: 0, color: Color(colors['text']!)),
                subtitleTextStyle: TextStyle(fontSize: 13, height: 1.45, letterSpacing: 0,
                    color: Color(colors['secondary']!)),
              ),
              child: ListView(children: switch (page) {
                'theme_setting' => _themeRows(pageContext),
                'cover_config' => _coverRows(),
                'welcome_style' => _welcomeRows(),
                _ => _settingRows(),
              }),
            ),
          ));
        },
      ),
    ));
  }

  Widget _section(String title, {bool divider = true}) => Container(
    margin: EdgeInsets.only(top: divider ? 6 : 0),
    decoration: divider ? BoxDecoration(border: Border(
        top: BorderSide(color: shiftReaderColor(Color(_colors['background']!), _period == 'night' ? 1.05 : .95)
            .withAlpha(127)))) : null,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text(title, style: TextStyle(fontSize: 13, height: 20 / 13, fontWeight: FontWeight.bold,
        color: Color(_colors['accent']!))),
  );

  List<Widget> _themeRows(BuildContext page) => [
        if (_lightIcon case final bool light)
          preferenceRow(_colors, _label('change_icon', '切换图标'), _label('change_icon_summary', '切换桌面图标'),
            _launcherIcon, trailing: Padding(padding: const EdgeInsets.symmetric(vertical: 8),
              child: _launcherPreview(light, 50))),
        preferenceRow(_colors, _label('welcome_style', '启动界面样式'), _label('welcome_style_summary', '设置启动图片和文字'),
            () => _settingsPage('welcome_style')),
        for (final (key, label, summary) in [
          ('transparentStatusBar', 'immersion_status_bar', 'status_bar_immersion'),
          ('immNavigationBar', 'imm_navigation_bar', 'imm_navigation_bar_s'),
        ])
          preferenceSwitch(_colors, _label(label, key), _label(summary, ''), _options[key] != false,
              (value) => _save(key, value)),
        _numericPreference('barElevation', 'bar_elevation', _options['barElevation'] ?? 4, 0, 32,
            _label('bar_elevation_s', '当前阴影大小：%s').replaceAll('%s', '${_options['barElevation'] ?? 4}'), reset: 4),
        _numericPreference('fontScale', 'font_scale', 10, 8, 16,
            _label('font_scale_summary', '当前字体大小：%.1f').replaceAll('%.1f',
                (MediaQuery.textScalerOf(page).scale(16) / 16).toStringAsFixed(1)), reset: 0),
        preferenceRow(_colors, _label('cover_config', '封面设置'), _label('cover_config_summary', '通用封面规则及默认封面样式'),
            () => _settingsPage('cover_config')),
        preferenceRow(_colors, _label('theme_list', '主题列表'), _label('theme_list_summary', '使用、保存、导入或分享主题'),
            () => _theme()),
        ..._paletteRows(false),
        ..._paletteRows(true),
      ];

  Widget _numericPreference(String key, String label, int current, int min, int max, String summary, {int? reset}) {
    final title = _label(label, label);
    return preferenceRow(_colors, title, summary, () async {
      if (key == 'webPort' && _web != null) {
        _report('请先关闭局域网 Web 服务');
        return;
      }
      final result = await showNumberPicker(context, _colors, {
        'title': title, 'min': min, 'max': max, 'value': current.clamp(min, max),
        'ink': displayMode(_options) == '3',
        if (reset != null) 'neutral': _label('btn_default_s', '默认'),
        'labels': {'ok': _label('ok', '确认'), 'cancel': _label('cancel', '取消')},
      });
      final value = result == 'reset' ? reset : result;
      if (!mounted || value is! int) return;
      if (key == 'preDownloadNum') {
        await _save('readingStyle', {...?_options['readingStyle'] as Map?, key: value});
      } else {
        await _save(key, value);
        if (key == 'fontScale' && mounted) widget.onDisplay(appLanguages[_options['language']], _labels, value);
      }
    });
  }

  bool _maintaining = false;

  Future<void> _maintenance(String title, String message, Future<void> Function() run) async {
    if (_maintaining) return;
    _maintaining = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => readerAlert(_colors, title, Text(message), [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_label('ok', '确认'))),
        ]),
      );
      if (!mounted || confirmed != true) return;
      await run();
      if (mounted) _report(_label('success', '成功'));
    } catch (error) {
      if (mounted) _report(error);
    } finally {
      _maintaining = false;
    }
  }

  Widget _cleanupPreference(String title, String scope, Future<void> Function() clean) =>
      preferenceRow(_colors, title, scope,
          () => _maintenance(title, "$scope\n${_label('sure_del', '是否确认删除？')}", clean));

  Future<void> _clearCache() async {
    await db.clearPrefetch();
    await cleanMangaCache(db, all: true);
    await clearPlaybackCache(db);
    _covers.clear();
    PaintingBinding.instance.imageCache.clear();
  }

  Future<void> _clearWebView() async {
    final controller = WebViewController();
    await controller.clearCache();
    await controller.clearLocalStorage();
    await WebViewCookieManager().clearCookies();
  }

  List<Widget> _settingRows() => [
        _choice('language', _label('language', '语言'), 'auto', {
          'auto': _label('language_auto', '跟随系统'), 'zh': _label('language_zh', '简体中文'),
          'tw': _label('language_tw', '繁體中文'), 'en': _label('language_en', 'English'),
          'hk': '繁體中文（香港）', 'ja': '日本語', 'vi': 'Tiếng Việt',
          'pt': 'Português', 'es': 'Español',
        }),
        _section(_label('main_activity', '主界面'), divider: false),
        preferenceSwitch(_colors, _label('pt_auto_refresh', '自动刷新'), _label('ps_auto_refresh', '打开软件时自动更新书籍'),
            _options['autoRefresh'] == true, (value) => _save('autoRefresh', value)),
        preferenceSwitch(_colors, _label('pt_default_read', '自动跳转最近阅读'), _label('ps_default_read', '默认打开书籍'),
            _options['defaultToRead'] == true, (value) => _save('defaultToRead', value)),
        for (final (key, label) in [
          ('showDiscovery', _label('show_discovery', '显示发现')),
          ('showRss', _label('show_rss', '显示订阅')),
        ])
          preferenceSwitch(_colors, label, '', _options[key] != false, (value) => _save(key, value)),
        _choice('defaultHomePage', _label('default_home_page', '默认主页'), 'bookshelf', {
          for (final key in homePages) key: _label(key == 'explore' ? 'discovery' : key, key),
        }),
        _section(_label('other_setting', '其它设置')),
        preferenceRow(_colors, _label('set_local_password', '设置本地密码'),
            _label('set_local_password_summary', '本地密码用来对备份的敏感信息加密和解密,如需在不同设备之间同步,本地密码需一致.'),
            () => editBackupPassword(context, _colors)),
        preferenceRow(_colors, _label('user_agent', '用户代理'), sourceUserAgent, () async {
          final value = await inputTextDialog(context, '用户代理（留空恢复默认）', sourceUserAgent);
          if (value == null || !mounted) return;
          if (value.length > 8192 || value.contains(RegExp(r'[^ -~]'))) {
            _report('请输入有效的 HTTP 用户代理');
            return;
          }
          await _save('userAgent', value.trim().isEmpty ? defaultUserAgent : value);
        }),
        if (Platform.isAndroid)
          preferenceSwitch(_colors, _label('web_service_wake_lock', 'WebService唤醒锁'),
              _label('web_service_wake_lock_summary', '开启 Web 服务时启用唤醒锁'), _options['webServiceWakeLock'] == true,
              (value) => _save('webServiceWakeLock', value)),
        preferenceRow(_colors, _label('book_tree_uri_t', '书籍保存位置'),
            _bookFolder?.toString() ?? _label('book_tree_uri_s', '从其它应用打开的书籍保存位置'),
            () async {
              final folder = await _chooseBookFolder();
              if (folder != null && mounted) await _save('defaultBookTreeUri', folder.toString());
            },
            trailing: _bookFolder == null ? null : IconButton(
              tooltip: _label('reset', '重置'), icon: const Icon(Icons.clear),
              onPressed: () => _save('defaultBookTreeUri', ''),
            )),
        _numericPreference('sourceEditMaxLine', 'source_edit_text_max_line',
            db.sourceEditMaxLine ?? 2147483647, 10, 2147483647,
            _label('source_edit_max_line_summary', '%s').replaceAll('%s', '${db.sourceEditMaxLine ?? 2147483647}')),
        preferenceRow(_colors, _label('check_source_config', '校验设置'),
            checkSourceSummary(context, db.checkOptions), _configureSourceChecks),
        preferenceRow(_colors, _label('direct_link_upload_rule', '直链上传规则'),
            _label('direct_link_upload_rule_summary', '用于导出书源书单时生成直链 URL'), () async {
              try {
                await editDirectLinkRule(context, _colors);
              } catch (_) {
                _report('无法读取直链上传规则，请检查本机存储');
              }
            }),
        preferenceSwitch(_colors, _label('anti_alias', '抗锯齿'), _label('pref_anti_alias_summary', '绘制图片时抗锯齿'),
            _options['antiAlias'] == true, (value) => _save('antiAlias', value)),
        _numericPreference('bitmapCacheSize', 'bitmap_cache_size', _options['bitmapCacheSize'] ?? 50, 1, 1024,
            _label('bitmap_cache_size_summary', r'%1$s MB').replaceAll(r'%1$s', '${_options['bitmapCacheSize'] ?? 50}')),
        _numericPreference('imageRetainNum', 'image_retain_number', _options['imageRetainNum'] ?? 0, 0, 999,
            _label('image_retain_number_summary', '保留已读章节数量 %s').replaceAll('%s', '${_options['imageRetainNum'] ?? 0}')),
        _numericPreference('preDownloadNum', 'pre_download', _options['readingStyle']?['preDownloadNum'] ?? 10, 0, 9999,
            _label('pre_download_s', '预先下载 %s 章正文').replaceAll('%s', '${_options['readingStyle']?['preDownloadNum'] ?? 10}')),
        preferenceSwitch(_colors, _label('replace_enable_default_t', '默认启用替换净化'),
            _label('replace_enable_default_s', '新加入书架的书是否启用替换净化'), db.replaceEnableDefault,
            (value) => _save('replaceEnableDefault', value)),
        preferenceSwitch(_colors, _label('media_button_on_exit_title', '全程响应耳机按键'),
            _label('media_button_on_exit_summary', '即使退出软件也响应耳机按键'), _options['mediaButtonOnExit'] != false,
            (value) => _save('mediaButtonOnExit', value)),
        preferenceSwitch(_colors, _label('read_aloud_by_media_button_title', '耳机按键启动朗读'),
            _label('read_aloud_by_media_button_summary', '通过耳机按键来启动朗读'), _options['readAloudByMediaButton'] == true,
            (value) => _save('readAloudByMediaButton', value)),
        preferenceSwitch(_colors, _label('ignore_audio_focus_title', '忽略音频焦点'),
            _label('ignore_audio_focus_summary', '允许与其他应用同时播放音频'), db.ignoreAudioFocus,
            (value) => _save('ignoreAudioFocus', value)),
        preferenceSwitch(_colors, _label('auto_clear_expired', '自动清除过期搜索数据'),
            _label('auto_clear_expired_summary', '超过一天的搜索数据'), _options['autoClearExpired'] != false,
            (value) => _save('autoClearExpired', value)),
        preferenceSwitch(_colors, _label('show_add_to_shelf_alert_title', '返回时提示放入书架'),
            _label('show_add_to_shelf_alert_summary', '阅读未放入书架的书籍在返回时提示放入书架'),
            _options['showAddToShelfAlert'] != false, (value) => _save('showAddToShelfAlert', value)),
        preferenceSwitch(_colors, _label('show_manga_ui', '漫画浏览'), '', _options['showMangaUi'] != false,
            (value) => _save('showMangaUi', value)),
        _numericPreference('webPort', 'web_port_title', _options['webPort'] ?? 1122, 1024, 60000,
            _label('web_port_summary', '当前端口 %s').replaceAll('%s', '${_options['webPort'] ?? 1122}')),
        _cleanupPreference(_label('clear_cache', '清理缓存'),
            _label('clear_cache_scope', '清除自动预读章节、漫画图片缓存、音频播放缓存和内存图片缓存。保留离线下载、本地书籍和手动修改。'), _clearCache),
        if (Platform.isAndroid)
          _cleanupPreference(_label('clear_webview_data', '清除 WebView 数据'),
              _label('webview_clear_scope', '清除内置浏览器缓存、网站存储和 Cookie，网站可能需要重新登录。'), _clearWebView),
        preferenceRow(_colors, _label('shrink_database', '压缩数据库'),
            _label('shrink_database_summary', '减小数据库文件的大小'),
            () => _maintenance(_label('sure', '确认'), _label('shrink_database', '压缩数据库'), db.shrinkDatabase)),
        _numericPreference('threadCount', 'threads_num_title', db.threadCount, 1, 999,
            _label('threads_num', '当前线程数 %s').replaceAll('%s', '${db.threadCount}')),
        if (_processText case final bool enabled)
          preferenceSwitch(_colors, _label('add_to_text_context_menu_t', '文字操作显示搜索'),
              _label('add_to_text_context_menu_s', '在文字操作菜单中显示趣读搜索'), enabled, _setProcessText),
        preferenceSwitch(_colors, _label('record_log', '记录日志'), _label('record_debug_log', '记录调试日志'),
          _options['recordLog'] == true, (value) {
            diagnostics.debug = value;
            _save('recordLog', value);
          },
        ),
        preferenceSwitch(_colors, _label('enable_record', '记录阅读时长'), '', _options['record'] != false,
            (value) => _save('record', value)),
        ListTile(
          title: Text(_label('import_file_name', '导入文件名')),
          subtitle: Text(db.bookImportFileName.isEmpty ? importRuleHint : db.bookImportFileName,
              maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () async {
            final rule = await editBookImportRule(context, _colors, db.bookImportFileName);
            if (mounted && rule != null) await _save('bookImportFileName', rule);
          },
        ),
        _choice('exportCharset', _label('export_charset', '导出编码'), db.exportCharset,
            {for (final name in exportCharsets) name: name}, summary: 'TXT'),
        for (final (key, title, ruleText, fallback) in [
          ('bookExportFileName', _label('export_file_name', '导出文件名'), db.bookExportFileName, '书名 作者：作者名'),
          ('episodeExportFileName', 'EPUB 分卷文件名', db.episodeExportFileName, '书名 作者：作者名 [卷号]'),
        ])
          ListTile(
            title: Text(title),
            subtitle: Text(ruleText.isEmpty ? fallback : ruleText,
                maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: () async {
              final rule = await inputTextDialog(context, '文件名 JS 表达式（name、author、epubIndex，留空恢复默认）',
                  ruleText, multiline: true);
              if (rule == null || !mounted) return;
              if (portableSettings({key: rule}).isEmpty) {
                _report('规则不能包含控制字符或超过 4096 个字符');
                return;
              }
              await _save(key, rule);
            },
          ),
        for (final (key, label, fallback) in [
          ('precisionSearch', _label('precision_search', '精准搜索'), false),
          ('exportPictureFile', _label('export_pics_file', 'TXT 导出图片文件'), false),
          ('exportUseReplace', '导出时使用本书净化规则', true),
          ('exportNoChapterName', _label('export_no_chapter_name', 'TXT 不导出章节名'), false),
        ])
          preferenceSwitch(_colors, label, '', _options[key] ?? fallback, (value) => _save(key, value)),
      ];

  Map<String, int> get _colors {
    if (displayMode(_options) == '3') {
      return const {
        'primary': 0xffffffff, 'background': 0xffffffff, 'text': 0xff000000,
        'accent': 0xff000000, 'divider': 0xff000000, 'secondary': 0xff333333, 'summary': 0xff333333,
      };
    }
    final dark = _period == 'night';
    return {
      'elevation': _options['barElevation'] ?? 4,
      'statusShade': _options['transparentStatusBar'] == false ? 0x40000000 : 0,
      if (_options['immNavigationBar'] == false) 'navigationShade': 0x40000000,
      ...appPalette(_options, dark),
      'text': dark ? 0xffeeeeee : 0xff212121,
      'secondary': dark ? 0xffbdbdbd : 0xff737373,
      'summary': dark ? 0xffb3b3b3 : 0xff616670,
      'divider': dark ? 0xff444444 : 0xffe3e3e3,
    };
  }

  @override
  Widget build(BuildContext context) {
    MediaQuery.platformBrightnessOf(context);
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!),
              TextButton(onPressed: _library == null ? _open : _reload, child: Text(_label('retry', '重试'))),
            ],
          ),
        ),
      );
    }
    if (_welcoming) {
      final title = _label('app_name', 'FunRead');
      Widget welcome({bool custom = false}) => WelcomeScreen(
        title: title,
        accent: Color(_colors['accent']!),
        showText: !custom || _options['${_period}Title'] != false,
        showIcon: !custom || _options['${_period}Logo'] != false,
      );
      return Material(
        color: Color(_colors['background']!),
        child: _background == null
            ? welcome()
            : Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(
                    _background!,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, _, _) =>
                        Stack(fit: StackFit.expand, children: [child, welcome(custom: true)]),
                    cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                    errorBuilder: (_, _, _) => welcome(),
                  ),
                ],
              ),
      );
    }
    final awaitingConsent = _items == null && _options['privacy'] != true;
    if (_items == null && !awaitingConsent) return const Material(child: Center(child: CircularProgressIndicator()));
    final theme = _colors;
    final wallpaper = awaitingConsent ? null : _wallpaper();
    if (wallpaper != null) theme['transparentPage'] = 1;
    final visible = _visiblePages;
    final discovery = visible.contains('explore');
    final rss = visible.contains('rss');
    BottomNavigationBarItem tab(String icon, String label, {bool badge = false}) {
      Widget image(String state) {
        final glyph = Builder(builder: (context) => Image.asset(
          'assets/navigation/${icon}_$state.png', width: 24, height: 24,
          color: IconTheme.of(context).color, excludeFromSemantics: true, filterQuality: FilterQuality.low,
        ));
        if (icon == 'books' && _options['waitCount'] == true && _refreshing.isNotEmpty) {
          return Badge.count(count: _refreshing.length, child: glyph);
        }
        return badge ? Badge(child: glyph) : glyph;
      }
      return BottomNavigationBarItem(icon: image('e'), activeIcon: image('s'), label: label);
    }
    final navigation = ReaderTheme(
      config: theme,
      child: MainNavigation(
        wallpaper: wallpaper,
        controller: _pages,
        background: Color(theme['bottom'] ?? theme['background']!),
        loading: _importing,
        accent: Color(theme['accent']!),
        inFolder: _folders && !_root,
        up: () => _action('folder', -100),
        reselect: (index) {
          if (visible[index] == 'bookshelf' && _scroll.hasClients) _scroll.jumpTo(0);
          if (visible[index] == 'explore') _explore.currentState?.compress();
        },
        pages: [
          _shelf(theme),
          if (awaitingConsent)
            for (final _ in visible.skip(1)) const SizedBox.shrink()
          else ...[
            if (discovery) LibrarySources(importJson: _importJson, key: const ValueKey(false), library: db, colors: theme,
                exploreKey: _explore, showChecks: _showSourceChecks,
                searchSource: _searchInSource,
                read: _read, openBook: _onlineInfo, cover: _bookCover, configureChecks: _configureSourceChecks),
            if (rss) LibrarySources(
              help: _sourceHelp, importJson: _importJson, key: const ValueKey(true), library: db, colors: theme, read: _read,
              rssHome: (rules: _subscriptions, importLink: _handle),
            ),
            _profile(transparent: wallpaper != null),
          ],
        ],
        tabs: [
          tab('books', _label('bookshelf', '书架')),
          if (discovery) tab('explore', _label('discovery', '发现')),
          if (rss) tab('rss_feed', _label('rss', '订阅')),
          tab('person', _label('my', '我的'), badge: _web != null),
        ],
      ),
    );
    if (awaitingConsent) return ExcludeSemantics(child: IgnorePointer(child: navigation));
    return navigation;
  }
}
