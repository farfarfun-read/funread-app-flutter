part of 'api.dart';

Future<List> _request(int handle, String action, Object? arguments) => Isolate.run(() {
  final response = _process<Object>(22, jsonEncode([handle, action, arguments]));
  if (response is Map) throw FormatException(response['error']);
  return response as List;
});

const sourceCheckKeys = ['search', 'discover', 'info', 'chapters', 'content'];

List<String> orderedGroupNames(Iterable<String> groups) {
  final names = groups.toSet().toList();
  if (names.length < 2) return names;
  final order = sourceManagementOrder(1, true, List.filled(names.length, 0), names);
  return [for (final i in order.first) names[i]];
}

int? sourceCheckSeconds(Object? value) {
  final seconds = value is int ? value : value is String ? int.tryParse(value, radix: 10) : null;
  // Dart stores the duration as a signed 64-bit count of microseconds.
  return seconds != null && seconds > 0 && seconds <= 0x7fffffffffffffff ~/ Duration.microsecondsPerSecond
      ? seconds : null;
}

Map<String, dynamic> sourceChecks(Object? value) {
  final options = value is Map ? value : const {};
  final info = options['info'] != false;
  final chapters = info && options['chapters'] != false;
  final discover = options['discover'] != false;
  return {
    'seconds': '${sourceCheckSeconds(options['seconds']) ?? 180}',
    'search': !discover || options['search'] != false,
    'discover': discover,
    'info': info,
    'chapters': chapters,
    'content': chapters && options['content'] != false,
  };
}

const exportCharsets = ['UTF-8', 'GB2312', 'GB18030', 'GBK', 'UTF-16', 'UTF-16LE', 'ASCII'];

String? exportEncoding(Object? value) {
  if (value is! String) return null;
  final name = value.trim().toUpperCase();
  if (name == 'UNICODE') return 'UTF-16';
  return exportCharsets.contains(name) ? name : null;
}

// A book's explicit useReplaceRule is resolved from the latest database row.
bool defaultBookReplacement(Map book, bool enabled) {
  final type = book['type'] as int? ?? 0;
  final String name = book['originName'] ?? book['bookUrl'] ?? '';
  return enabled && (type & 64) == 0 && !(book['origin'] == 'loc_book' && name.toLowerCase().endsWith('.epub'));
}

String bookAuthor(String value) => value.replaceAll(RegExp(r'^\s*作\s*者[:：\s]+|\s+著'), '').trim();

String? bookCoverPath(Map book) =>
    (book['customCoverUrl'] ?? '').isEmpty ? book['coverUrl'] : book['customCoverUrl'];

// A confirmed WebDAV position may come from a faster clock. Only local reader
// actions can use the opened snapshot as a floor. Web clients supply their own time.
int readerProgressTime(Map book) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final int opened = book['durChapterTime'] ?? 0;
  return now < opened ? opened : now;
}

Future<String> exportFilename(String name, String rawAuthor, String script, {int? volume}) async {
  final author = bookAuthor(rawAuthor);
  return await exportFilenameRule(name, author, script, volume: volume) ??
      '$name 作者：$author${volume == null ? "" : " [$volume]"}';
}

Future<List<String>?> importFilenameRule(String filename, String script) async {
  if (script.trim().isEmpty || script.length > 4096 || script.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
    return null;
  }
  final dot = filename.lastIndexOf('.');
  final stem = dot < 0 ? filename : filename.substring(0, dot);
  return Isolate.run(() {
    try {
      final result = sourceScript('globalThis.name = ""; globalThis.author = "";\n$script\n;[name, author]', {'src': stem});
      if (result is! List || result.length != 2 ||
          result.any((value) => value != null && value is! String && value is! num)) {
        return null;
      }
      final name = result.first?.toString() ?? '';
      final author = result.last?.toString() ?? '';
      if (name.trim().isEmpty || [name, author].any((value) =>
          value.length > 4096 || utf8.encode(value).length > 4096 || value.contains(RegExp(r'[\x00-\x1f\x7f-\x9f]')))) {
        return null;
      }
      return [name, author.length == stem.length ? '' : author];
    } on Exception {
      // Android falls back to the built-in patterns when the filename script fails.
      return null;
    }
  });
}

Future<String?> exportFilenameRule(String name, String author, String script, {int? volume}) async {
  if (script.trim().isEmpty || script.length > 4096 || script.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
    return null;
  }
  return Isolate.run(() {
    try {
      final result = sourceScript('var name=book.name, author=book.author, epubIndex=${jsonEncode(volume ?? "")};\n$script', {
        'book': {'name': name, 'author': author},
      });
      if (result is String && result.trim().isNotEmpty) return result;
      if (result is num) return result.toString();
    } on FormatException {
      return null;
    } on ScriptRequest {
      return null;
    }
    return null;
  });
}

enum ChapterRefresh { current, after, all }
enum ProgressDirection { pull, overwrite, sync }

const _onlineSpace = r'(?:\u00a0|&(?:amp;)*(?:nbsp|#0*160|#x0*a0);)';
final _onlineSpaces = RegExp('$_onlineSpace(?:[ \\t　]*$_onlineSpace)*', caseSensitive: false);

// Some book sites return escaped spacing even after extracting the text node.
// Only decode these specific spaces. In particular, leave examples like
// “&nbsp;” or “&amp;nbsp;” alone and never parse arbitrary HTML.
String normalizeOnlineSpaces(String text, {List<List<int>>? offsets}) {
  if (!text.contains('&') && !text.contains('\u00a0')) return text;
  var removed = 0;
  return text.replaceAllMapped(_onlineSpaces, (match) {
    final value = match[0]!;
    if (!value.contains('\u00a0') && !value.contains('&', 1)) {
      final left = match.start == 0 ? '' : text[match.start - 1];
      final right = match.end == text.length ? '' : text[match.end];
      if (left.isNotEmpty && right.isNotEmpty &&
          const {'``', '""', "''", '“”', '‘’', '「」', '『』'}.contains('$left$right')) {
        return value;
      }
    }
    removed += value.length - 1;
    if (value.length > 1) offsets?.add([match.end, match.end - removed]);
    return ' ';
  });
}

typedef FilteredChapter = ({
  String text,
  List<int> effective,
  int? titleOffset,
  List<int> anchors,
  int prefix,
  List conversion,
  bool onlineSpaces,
});

class ChapterContent {
  const ChapterContent(this.text, [this.images = const [], this.anchors = const [], this.changes]);
  ChapterContent.fromList(List row) : this(row[0], List<String>.from(row[1]), List<int>.from(row[2]));
  final String text;
  final List<String> images;
  final List<int> anchors;
  final Map<String, String?>? changes;
}

class Library {
  Library._(this._handle, this.directoryPath);
  final String directoryPath;

  final int _handle;
  int threadCount = 16;
  int? sourceEditMaxLine;
  Future<void> Function()? onRuleHelpRead;
  Map<String, dynamic> checkOptions = sourceChecks(null);
  String checkKeyword = '我的';
  bool coverOnlyWifi = false;
  bool replaceEnableDefault = true;
  bool ignoreAudioFocus = false, readAloudWakeLock = false, audioPlayWakeLock = false;
  bool pauseReadAloudWhilePhoneCalls = false;
  bool _tocCountWords = true, tocUiUseReplace = false;
  int chineseConverter = 0;
  String bookImportFileName = '';
  int localBookImportSort = 0;
  String exportCharset = 'UTF-8', bookExportFileName = '', episodeExportFileName = '';
  String exportType = 'TXT';
  String paragraphIndent = '　　';
  bool showChapterTitle = true;
  Map exportLabels = const {};
  Uri? exportBookPath;
  bool exportToWebDav = false, parallelExportBook = false;
  bool precisionSearch = false, exportUseReplace = true, exportNoChapterName = false, exportPictureFile = false;
  bool enableCustomExport = false;

  void preferences(Map values) {
    threadCount = switch (values['threadCount']) {
      final int count when count >= 1 && count <= 999 => count,
      _ => 16,
    };
    sourceEditMaxLine = values['sourceEditMaxLine'];
    checkOptions = sourceChecks(values['checkSource']);
    coverOnlyWifi = values['loadCoverOnlyWifi'] == true;
    replaceEnableDefault = values['replaceEnableDefault'] != false;
    ignoreAudioFocus = values['ignoreAudioFocus'] == true;
    pauseReadAloudWhilePhoneCalls = values['pauseReadAloudWhilePhoneCalls'] == true;
    readAloudWakeLock = values['readAloudWakeLock'] == true;
    audioPlayWakeLock = values['audioPlayWakeLock'] == true;
    _tocCountWords = values['readingStyle']?['tocCountWords'] != false;
    tocUiUseReplace = values['readingStyle']?['tocUiUseReplace'] == true;
    showChapterTitle = values['readingStyle']?['titleMode'] != 2;
    chineseConverter = switch (values['readingStyle']?['converter']) { 1 => 1, 2 => 2, _ => 0 };
    exportCharset = exportEncoding(values['exportCharset']) ?? 'UTF-8';
    exportType = values['exportType'] == 1 ? 'EPUB' : 'TXT';
    paragraphIndent = '　' * switch (values['readingStyle']?['indent']) {
      final int count when count >= 0 && count <= 4 => count,
      _ => 2,
    };
    exportToWebDav = values['webDavCacheBackup'] == true;
    parallelExportBook = values['parallelExportBook'] == true;
    if (values['exportBookPath'] case final String path) {
      final folder = Uri.tryParse(path);
      exportBookPath = folder != null && (folder.scheme == 'file' && folder.path.startsWith('/') ||
          folder.scheme == 'content' && folder.pathSegments.firstOrNull == 'tree') ? folder : null;
    }
    bookImportFileName = values['bookImportFileName'] ?? '';
    localBookImportSort = switch (values['localBookImportSort']) { 1 => 1, 2 => 2, _ => 0 };
    episodeExportFileName = values['episodeExportFileName'] ?? '';
    bookExportFileName = values['bookExportFileName'] ?? '';
    precisionSearch = values['precisionSearch'] == true;
    exportUseReplace = values['exportUseReplace'] != false;
    exportNoChapterName = values['exportNoChapterName'] == true;
    exportPictureFile = values['exportPictureFile'] == true;
    enableCustomExport = values['enableCustomExport'] == true;
  }

  int sourceWorkers(int count) {
    return sourcePolicy({'action': 'batch', 'count': count, 'limit': threadCount})['workers'];
  }

  final _updates = StreamController<Set<String>>.broadcast();
  Stream<Set<String>> get changes => _updates.stream;

  static Future<Library> open(String directory, String locale) async {
    final result = await _request(0, 'open', [directory, locale]);
    return Library._(result.first as int, directory);
  }

  Future<void> close() async {
    if (_updates.isClosed) return;
    await _updates.close();
    await _request(_handle, 'close', const []);
  }

  Future<dynamic> _call(String operation, [Object? input = const []]) async {
    if (_updates.isClosed) throw StateError('书库已关闭');
    final response = await _request(_handle, operation, input);
    final changed = Set<String>.from(response[1]);
    if (changed.isNotEmpty && !_updates.isClosed) _updates.add(changed);
    return response.first;
  }

  static List<Map<String, dynamic>> _rows(List data) {
    if (data.isEmpty) return const [];
    final keys = List<String>.from(data.first);
    return [for (final row in data.skip(1)) Map<String, dynamic>.fromIterables(keys, row)];
  }

  Future<List<Map<String, dynamic>>> _read(String action, [List args = const []]) async =>
      _rows(await _call(action, args));

  Future<List> shelf(Map options) {
    final id = _handle;
    return Isolate.run(() => shelfRows((id, options)));
  }

  Future<List<String>> sourceGroups(String table) async =>
      orderedGroupNames((await _call('sourceGroups', table)).cast<String>());
  Future<int> renameSourceGroup(String table, String old, String next) async =>
      await _call('renameSourceGroup', [table, old, next]);

  Future<Map> sources(String kind, String search) {
    final id = _handle;
    return Isolate.run(() => homeSources((id, kind, search)));
  }

  Future<Map> records(int sort, String search) {
    final id = _handle;
    return Isolate.run(() => recordPage((id, sort, search)));
  }

  Future<List> allBookmarks() {
    final id = _handle, title = showChapterTitle;
    return Isolate.run(() => bookmarkSections(id, showTitle: title));
  }

  Future<Map> favorites() {
    final id = _handle;
    return Isolate.run(() => favoriteGroups(id));
  }

  Future<List<Map>> rules(String kind) {
    final id = _handle;
    return Isolate.run(() => storedRows((id, kind)));
  }

  Future<List<Map>> articles(String origin, String category) {
    final id = _handle;
    return Isolate.run(() => storedArticles((id, origin, category)));
  }

  Future<List> syncProgress(Map book, String? remote, {
    bool preview = false, bool reading = false, ProgressDirection? direction,
  }) async {
    final now = DateTime.now();
    return await _call(preview ? 'previewProgress' : 'syncProgress', [
      {...book, 'pdfTitleHidden': !showChapterTitle}, remote, now.millisecondsSinceEpoch,
      if (reading || direction != null) [now.year, now.month, now.day],
      if (direction != null) direction.name,
    ]);
  }
  Future<List> backupAccounts(String path, String password) async =>
      await _call('backupAccounts', [path, password]);
  Future<String> backupAndroid(Object preferences) async => await _call('backupAndroid', preferences);
  Future<String> backup(Map settings) async => await _call('backup', settings);
  Future<void> shrinkDatabase() => _call('shrinkDatabase');
  Future<void> clearExpired(DateTime now, {required bool search}) =>
      _call('clearExpired', [now.millisecondsSinceEpoch, search]);
  Future<Map> restore(String path, {List<String> exclude = const []}) async => await _call('restore', [path, exclude]);
  Future<List<Map>> books() => _read('books');
  Future<List<Map>> groups({bool all = false}) => _read(all ? 'manageGroups' : 'groups');
  Future<Set<String>> searchKeys() async {
    final List rows = await _call('searchKeys');
    return {for (final row in rows.skip(1)) row[0] as String};
  }
  Future<List<Map>> search(String text) => _read('find', [text, text]);
  Future<bool> hasDirectory(String url) async => await _call('hasDirectory', [url]);
  Future<List<Map>> directory(String url, [String query = '']) =>
      query.isEmpty ? _read('chapters', [url]) : _read('chapterSearch', [url, query]);
  Future<Map?> chapterRow(String url, int index) async => (await _read('chapter', [url, index])).firstOrNull;
  Future<Map?> lastRead() async => (await _read('lastRead')).firstOrNull;
  Future<Map?> book(String url) async => (await _read('book', [url])).firstOrNull;
  Future<Map?> named(String name, [String? author]) async =>
      (author == null ? await _read('byName', [name]) : await _read('byAuthor', [name, author])).firstOrNull;
  Future<List<Map>> marks(Map book) => _read('bookmarks', [book['name'], book['author']]);
  Future<List<Map>> history({bool recent = false, String query = ''}) =>
      query.isEmpty ? _read(recent ? 'recent' : 'history') : _read('searchHistory', [query]);
  Future<List<Map>> allSources(bool rss) => rss ? rssSources() : _read('bookSources');
  Future<List<Map>> usedBookSources() => _read('usedBookSources');
  Future<List<Map>> candidates(String name) => _read('candidates', [name]);
  Future<void> clearCandidates(List<Map> rows) => _call('clearCandidates', [
    for (final row in rows) [row['bookUrl'], row['origin'], row['time']],
  ]);
  Future<List<Map>> updateCandidates(Map source, String name, int started, List<Map> rows) async {
    if (rows.isEmpty) return [];
    final origin = source['bookSourceUrl'];
    final count = await _call('updateCandidates', [origin, source['lastUpdateTime'], name, started, rows]);
    if (count == rows.length) return [for (final row in rows) {...row, 'time': started}];
    // A parallel search already saved a newer copy. Keep its fields and version.
    final urls = rows.map((row) => row['bookUrl']).toSet();
    return (await candidates(name)).where((row) => row['origin'] == origin && urls.contains(row['bookUrl'])).toList();
  }

  Future<int> sourceChapter(int index, int total, String title, List<Map> chapters) async =>
      await _call('sourceChapter', [index, total, title, [for (final chapter in chapters) chapter['title']]]);
  Future<bool> hasChapterEdits(String url) async => await _call('hasChapterEdits', [url]);
  Future<void> cacheCandidates(Map source, String name, List<Map> rows, {bool coverOnly = false}) =>
      _call(coverOnly ? 'cacheCover' : 'cacheCandidates', [
    source['bookSourceUrl'], source['lastUpdateTime'], name, DateTime.now().millisecondsSinceEpoch, rows,
  ]);
  Future<void> cacheSearch(Map source, int started, List<Map> rows, {bool explore = false}) =>
      _call(explore ? 'cacheExplore' : 'cacheSearch', [
    source['bookSourceUrl'], source['lastUpdateTime'], null, started, rows,
  ]);
  Future<Map?> findSource(bool rss, String key) async {
    final rows = await _read(rss ? 'rssSource' : 'bookSource', [key]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<Map> source(bool rss, String key) async =>
      await findSource(rss, key) ?? (throw const FormatException('来源已删除'));

  Future<String> sourceVariable(String url) async => await _call('sourceVariable', [url]);
  Future<void> saveVariable(String url, String old, String value) => _call('saveVariable', [url, old, value]);
  Future<void> saveBookVariable(Map book, String value) =>
      _call('saveBookVariable', [..._identity(book), book['variable'], value]);
  Future<void> saveBookCover(Map book, String cover, {bool automatic = false}) => _call('saveBookCover', [
    ..._identity(book), book['customCoverUrl'], cover, if (automatic) book['lastCheckTime'] as int,
  ]);
  Future<Map> runtimeSource(Map row, {bool session = true}) async {
    final String? url = row['bookSourceUrl'] ?? row['sourceUrl'];
    // Debugging and external intents can also receive an already active row.
    if (!session && row.containsKey(#session)) row = {...row}..remove(#session);
    if (url == null || url.isEmpty) return row;
    final value = await sourceVariable(url);
    return {...row, #variable: value, if (session) #session: true};
  }

  Future<void> articleSettings(Map source, int style, {bool clear = false}) =>
      _call(clear ? 'clearArticles' : 'articleStyle', [source['sourceUrl'], source['lastUpdateTime'], style]);

  Future<void> articleContent(Map source, String link, String content, {String? variable}) =>
      _call('articleContent', [source['sourceUrl'], link, source['lastUpdateTime'], content, variable, source[#variable]]);

  Future<void> saveSubscription(Map? row, String name, String url, int type, {
    String duplicate = '此 URL 已订阅',
  }) => _call('saveSubscription', [
    row,
    name.trim(),
    url.trim(),
    type,
    DateTime.now().millisecondsSinceEpoch,
    duplicate,
  ]);
  Future<void> deleteSubscription(Map row) => _call('deleteSubscription', [row]);
  Future<void> moveSubscription(List<int> ids, int id, int target) => _call('moveSubscription', [ids, id, target]);
  void _moveVisible(List<Map> all, List<Map> rows, String key, String order, int from, int to, bool reverse) {
    final visible = {for (final row in rows) row[key]: row};
    final slots = [for (final (i, row) in all.indexed) if (visible.containsKey(row[key])) i];
    if (reverse) slots.setAll(0, slots.reversed.toList());
    if (slots.length != rows.length || slots.indexed.any((pair) =>
        all[pair.$2][key] != rows[pair.$1][key] || all[pair.$2][order] != rows[pair.$1][order])) {
      throw const FormatException('排序已变更，请重新排序');
    }
    final moved = rows.toList();
    moved.insert(to, moved.removeAt(from));
    for (final (i, slot) in slots.indexed) {
      all[slot] = moved[i];
    }
  }

  Future<void> reorderReplacements(List<Map> rows, int from, int to) async {
    if (from == to) return;
    final segment = rows.getRange(from < to ? from : to, (from > to ? from : to) + 1);
    if (segment.map((row) => row['order']).toSet().length != segment.length) {
      final all = (await replacements()).cast<Map>();
      _moveVisible(all, rows, 'id', 'order', from, to, false);
      await _call('orderReplacements', [
        [for (final (i, row) in all.indexed) [row['id'], row['order'], i]], false,
      ]);
      return;
    }
    final move = ruleMove({
      'revision': 0, 'direction': 1, 'books': false, 'picker': false, 'filtered': false,
    }, [
      for (final row in rows) {'id': row['id'].toString(), 'order': row['order']},
    ], from, to);
    final orders = move['orders'] as Map;
    await _call('orderReplacements', [
      [for (final row in rows)
        if (orders[row['id'].toString()] case final int order) [row['id'], row['order'], order]],
      false,
    ]);
  }

  Future<void> reorderSources(bool rss, List<Map> rows, int from, int to, {required bool reverse}) async {
    if (from == to) return;
    final key = rss ? 'sourceUrl' : 'bookSourceUrl';
    // Equal priorities in a filtered list must not displace hidden rows.
    final segment = rows.getRange(from < to ? from : to, (from > to ? from : to) + 1);
    if (segment.map((row) => row['customOrder']).toSet().length != segment.length) {
      final all = await allSources(rss);
      _moveVisible(all, rows, key, 'customOrder', from, to, reverse);
      await _call(rss ? 'orderRss' : 'orderBooks', [
        [for (final row in all) _sourceSnapshot(rss, row)],
        [for (var i = 0; i < all.length; i++) i],
        false,
      ]);
      return;
    }
    final move = ruleMove({
      'revision': 0, 'direction': reverse ? -1 : 1, 'books': false, 'picker': false, 'filtered': false,
    }, [
      for (final row in rows) {'id': row[key], 'order': row['customOrder']},
    ], from, to);
    final orders = move['orders'] as Map;
    final changed = rows.where((row) => orders.containsKey(row[key])).toList();
    await _call(rss ? 'orderRss' : 'orderBooks', [
      [for (final row in changed) _sourceSnapshot(rss, row)],
      [for (final row in changed) orders[row[key]]],
      false,
    ]);
  }

  Future<void> changeSources(bool rss, List<Map> rows, String action, {String? group}) {
    final selected = [for (final row in rows) _sourceSnapshot(rss, row)];
    return switch (action) {
      '置顶' || '置底' => _call(rss ? 'moveRss' : 'moveBooks', [selected, action == '置顶']),
      '开启发现' || '关闭发现' when !rss => _call('enableExplore', [selected, action == '开启发现']),
      '启用' || '禁用' => _call(rss ? 'enableRss' : 'enableBooks', [selected, action == '启用']),
      '删除' => _call('removeSelected', [!rss, selected]),
      '添加分组' when group != null => _call('addSourceGroups', [!rss, selected, group]),
      '移除分组' when group != null => _call('removeSourceGroups', [!rss, selected, group]),
      '分组' when group != null => _call('groupSources', [!rss, selected, group]),
      _ => throw const FormatException('无法执行该操作'),
    };
  }

  Future<void> editSource(bool rss, Map original, Map draft) =>
      _call('editSource', [rss, _sourceSnapshot(rss, original), draft, DateTime.now().millisecondsSinceEpoch]);

  Future<Map> saveSourceDraft(bool rss, Map? original, Map draft) async =>
      _rows(await _call('saveSourceDraft', [
        rss, original == null ? null : _sourceSnapshot(rss, original), draft, DateTime.now().millisecondsSinceEpoch,
      ])).single;

  Future<Map> recordSourceCheck(Map original, int elapsed, Duration timeout, Map options, List<String> issues) async =>
      _rows(await _call('recordSourceCheck', [
        original, elapsed, timeout.inMilliseconds, options['search'] == true,
        options['discover'] == true && (original['exploreUrl'] ?? '').trim().isNotEmpty, issues,
      ])).single;

  Future<Map> saveSpeech(Map? old, Map draft) async {
    // Use the same full HttpTTS update and revision check as a reviewed import.
    // Neither a pasted id nor a published timestamp can replace the editor's base.
    final now = DateTime.now().microsecondsSinceEpoch;
    final id = old?['id'] ?? now ~/ 1000;
    final stored = <String, dynamic>{
      ...?old, ...draft, 'id': id,
      'name': (draft['name'] as String).trim(),
      'enabledCookieJar': [true, 1].contains(draft['enabledCookieJar'] ?? old?['enabledCookieJar']),
    }..remove('lastUpdateTime');
    await _call('reviewRules', ['httpTts', [[old, stored]], now]);
    final revision = old?['lastUpdateTime'] as int? ?? 0;
    final expected = now > revision ? now : revision + 1;
    final saved = (await speechEngines()).where((row) => row['id'] == id && row['lastUpdateTime'] == expected).firstOrNull;
    if (saved == null) throw const FormatException('语音服务已变更，请重新打开');
    return saved;
  }
  Future<void> deleteSpeech(Map row) => _call('deleteSpeech', [row['id'], row['lastUpdateTime']]);
  Future<List<Map>> speechEngines() => _read('speechEngines');

  // Imported timestamps are display/export data. Always use the unmodified
  // database snapshot when authorizing a write or opening a source session.
  Future<List<int>> importVersions(String kind, List<Map> rows) async {
    if (rows.isEmpty) return const [];
    final (table, key) = switch (kind) {
      'bookSource' => ('book_sources', 'bookSourceUrl'),
      'rssSource' => ('rssSources', 'sourceUrl'),
      'httpTts' => ('httpTTS', 'id'),
      _ => throw const FormatException('来源类型无效'),
    };
    return List<int>.from(await _call('importVersions', [table, [
      for (final row in rows) [row[key].toString(), row['lastUpdateTime'] ?? 0],
    ]]));
  }

  Future<List<Map>> publishedSources(String kind, List<Map> rows) async {
    final times = await importVersions(kind, rows);
    return [for (final (i, row) in rows.indexed) {...row, 'lastUpdateTime': times[i]}];
  }

  Future<int> importRules(String kind, List<Map> rows) =>
      reviewRules(kind, [for (final row in rows) [null, row]]);

  Future<int> reviewRules(String kind, List<List<Map?>> rows) async =>
      await _call('reviewRules', [kind, rows, DateTime.now().microsecondsSinceEpoch]);
  Future<int> reviewSources(bool rss, List<List<Map?>> rows) async =>
      await _call('reviewSources', [rss, rows, DateTime.now().millisecondsSinceEpoch]);

  Future<int> importSources(bool rss, bool replace, List<Map> rows) async =>
      await _call('importSources', [rss, replace, DateTime.now().millisecondsSinceEpoch, rows]);
  Future<void> removeSource(bool rss, Map row) => changeSources(rss, [row], '删除');

  Future<void> removeWebSources(bool rss, List<(int, Map)> rows) => _call('removeWebSources', [
    rss, [for (final (revision, row) in rows) [revision, row]],
  ]);

  Map _sourceSnapshot(bool rss, Map row) => !rss
      ? row
      : {
          ...row,
          for (final key in ['enabledCookieJar', 'singleUrl', 'enableJs', 'loadWithBaseUrl'])
            key: row[key] == null ? null : row[key] == 1,
        };

  List _identity(Map book) => [book['bookUrl'], book['origin'], book['name'], book['author']];
  Future<void> editMetadata(Map book, Map draft) => _call('editMetadata', [
    book,
    [draft['name'].trim(), draft['author'].trim(), draft['type'], draft['cover'].trim(), draft['intro']],
  ]);
  Future<void> removeBooks(List<Map> rows) => _call('removeBooks', rows.map(_identity).toList());
  Future<void> orderBooks(List<Map> rows) => _call('orderSelectedBooks', [
    for (final row in rows) [_identity(row), row['order']],
  ]);
  Future<void> showGroup(Map row, bool show) => _call('showGroup', [_group(row), show]);
  Future<void> orderGroups(List<Map> rows) => _call('orderGroups', [
    [
      for (final (i, row) in rows.indexed) [_group(row), i],
    ],
  ]);
  Future<Set<String>> refreshUrls() async => {for (final row in await _read('refreshUrls')) row['bookUrl']};
  Future<void> refreshFailed(Map book) => _call('refreshFailed', [..._identity(book), book['lastCheckTime']]);
  Future<void> switchOnline(Map previous, Map book, List<Map> entries, int version, {
    bool discardEdits = false, bool changeType = false,
  }) => _call('switchOnline', [
    book,
    entries,
    version,
    [..._identity(previous), previous['lastCheckTime'], discardEdits, changeType, previous['variable'] ?? ''],
    DateTime.now().millisecondsSinceEpoch,
  ]);
  Future<void> onlineBook(Map book, List<Map> entries, int version, {int? previous, bool auto = false}) {
    if (book.containsKey('downloadUrls')) {
      book = {...book, 'tocUrl': ''}..remove('downloadUrls')..remove('variable');
    }
    return _call(auto ? 'autoRefresh' : 'onlineBook', [
      book, entries, version, previous, DateTime.now().millisecondsSinceEpoch,
    ]);
  }
  Future<void> addShelfBook(Map source, Map book) {
    final row = {...book, 'tocUrl': book['tocUrl'] ?? ''}..remove('downloadUrls');
    if (source['bookSourceType'] == 3) {
      row['tocUrl'] = '';
      row.remove('variable');
    }
    return _call('addShelfBook', [row, const [], source['lastUpdateTime'], null, DateTime.now().millisecondsSinceEpoch]);
  }
  Future<void> previewOnline(Map book, List<Map> entries, int version) => _call(
    'previewOnline', [book, entries, version, null, DateTime.now().millisecondsSinceEpoch],
  );
  Future<void> finishPreview(Map book, bool keep) =>
      _call('finishPreview', [..._identity(book), book['lastCheckTime'], keep]);

  Future<List> saveArticles(
    Map source, String sort, List<Map> rows, {bool paged = false, int? after, String? next}
  ) async => await _call('subscribe', {
    'origin': source['sourceUrl'],
    'revision': source['lastUpdateTime'],
    'sourceVariable': ?source[#variable],
    'sort': sort,
    'items': rows,
    'now': DateTime.now().millisecondsSinceEpoch,
    'paged': paged,
    'after': ?after,
    'next': ?next,
  });
  Future<void> readArticle(String link, String title) =>
      _call('readArticle', [link, title, DateTime.now().millisecondsSinceEpoch]);
  Future<void> starArticle(String origin, String link) =>
      _call('starArticle', [origin, link, DateTime.now().millisecondsSinceEpoch]);
  Future<Map?> favorite(String origin, String link) async => (await _read('favorite', [origin, link])).firstOrNull;
  Future<List<Map>> rssHistory() => _read('rssHistory');
  Future<Map?> historyArticle(String link) async => (await _read('historyArticle', [link])).firstOrNull;
  Future<List<Map>> rssSources() => _read('rssSources');
  Future<Map?> article(String origin, String link) async => (await _read('article', [origin, link])).firstOrNull;
  Future<List<Map>> servers() => _read('servers');
  Future<Map?> legacyCoverRule() async => await _call('legacyCoverRule');
  Future<List> settings(String page, int sdk) async => await _call('settings', [page, sdk]);
  Future<List> _filter(String action, List args, int mode) async {
    final result = await _call(action, args);
    if (result != null) return result;
    await renderChapter('', mode, 0);
    return await _call(action, args) ?? (throw const FormatException('无法载入简繁词典'));
  }

  Future<List<String>> filtered(Map book, List<String> text, {
    bool title = false, String chapter = '', bool useReplace = true, int? converter,
  }) async {
    final mode = converter ?? chineseConverter;
    return List<String>.from(await _filter('filteredText', [
      book['bookUrl'] ?? '', book['name'], book['origin'], title, text, chapter,
      null, defaultBookReplacement(book, replaceEnableDefault), null, useReplace, mode,
    ], mode));
  }

  Future<FilteredChapter> filteredChapter(Map book, Map row, String text, {
    List<int> anchors = const [], bool useReplace = true, int? converter,
  }) async {
    final mode = converter ?? chineseConverter;
    final result = await _filter('filteredChapter', [
      book['bookUrl'], book['name'], book['origin'], false, [text], row['rawTitle'] ?? row['title'],
      // Duplicate headings are identified before conversion, even when the TOC was already translated.
      [row['url'], row['rawTitle'] == null || !useReplace || mode != 0 ? null : row['title']],
      defaultBookReplacement(book, replaceEnableDefault), anchors, useReplace, mode,
    ], mode);
    // Old online caches can contain literal entities. Leave local files and
    // hand-edited chapters verbatim, even when the original book was online.
    final onlineSpaces = book['origin'] != 'loc_book' && _onlineSpaces.hasMatch(text) &&
        (row['bookUrl'] == null || row['index'] == null || await chapterEdit(row) != text);
    return (
      text: result[0] as String,
      onlineSpaces: onlineSpaces,
      effective: List<int>.from(result[1]),
      titleOffset: result[2] as int?,
      anchors: anchors.isEmpty ? anchors : List<int>.from(result[3]),
      prefix: mode == 0 ? 0 : result[4] as int,
      conversion: mode == 0 ? const [] : result[5] as List,
    );
  }

  Future<void> displayTitles(Map book, List<Map> entries, {int? converter}) async {
    final mode = converter ?? chineseConverter;
    final lines = RegExp(r'[\r\n]');
    final original = [for (final entry in entries) (entry['rawTitle'] ?? entry['title']) as String];
    final raw = [for (final title in original) title.replaceAll(lines, '')];
    final plain = mode == 0 ? raw : await filtered(book, raw, title: true, useReplace: false, converter: mode);
    final titles = await filtered(book, plain, title: true, converter: 0);
    for (final (index, entry) in entries.indexed) {
      entry['rawTitle'] = original[index];
      if (plain[index] == original[index]) {
        entry.remove('convertedTitle');
      } else {
        entry['convertedTitle'] = plain[index];
      }
      entry['title'] = titles[index];
    }
  }

  Future<List<Map>> readingDirectory(Map book, {int? converter}) async {
    final entries = await directory(book['bookUrl']);
    await displayTitles(book, entries, converter: converter);
    return entries;
  }

  Future<String> previewRule(Map draft, String text) async => await _call('previewReplacement', [draft, text]);
  Future<void> saveReplacement(Map? original, Map draft) => _call('saveReplacement', [original, draft]);
  Future<void> changeReplacements(List<Map> rows, bool? enabled) =>
      _call(enabled == null ? 'deleteReplacements' : 'enableReplacements', [rows, enabled]);
  Future<void> moveReplacements(List<Map> rows, bool top, {bool batch = false}) =>
      _call('moveReplacements', [rows, top, batch ? 2 : 0]);
  Future<List> exportReplacements(List<Map> rows) async => await _call('exportReplacements', [rows]);

  Future<int> splitLongChapter(Map chapter, bool split) async =>
      await _call('splitLongChapter', [chapter['bookUrl'], chapter['url'], split]);

  Future<int> reverseToc(Map book, int index, String key, bool reversed) async => await _call('reverseToc', {
    'book': _identity(book), 'revision': book['lastCheckTime'], 'anchor': [index, key], 'reversed': reversed,
  });

  Future<int> reindexText(Map chapter, String value, {bool charset = false, int? pages}) async =>
      await _call(charset ? 'changeCharset' : 'reindexText', [chapter['bookUrl'], chapter['url'], value, ?pages]);

  Future<int> refreshText(Map book, Map? chapter) async =>
      await _call('refreshText', [book['bookUrl'], chapter?['url'] ?? '', book['tocUrl'] ?? '']);

  Future<int> refreshPdf(Map book, Map? chapter, int pages) async =>
      await _call('refreshText', [book['bookUrl'], chapter?['url'] ?? '', book['tocUrl'] ?? '', pages]);

  Future<int> seedToc() async => await _call('seedToc');

  Future<void> saveRule(bool toc, Map? base, Map row) => toc
      ? _call('saveToc', [
          base == null ? null : int.parse(base['id']),
          {...row, 'id': base == null ? DateTime.now().millisecondsSinceEpoch : int.parse(base['id'])},
        ])
      : _call('saveDict', [base?['name'], row]);
  Future<void> changeRules(bool toc, List<Map> rows, bool? enabled) => _call(toc ? 'txtTocRules' : 'dictRules', [
    {
      'action': enabled == null ? 'delete' : 'enable',
      'ids': [for (final row in rows) row['id']],
      'enabled': ?enabled,
    },
  ]);
  Future<void> moveTocRule(Map row, bool top) => _call('txtTocRules', [
    {'action': top ? 'top' : 'bottom', 'id': int.parse(row['id'])},
  ]);
  Future<void> reorderRules(bool toc, List<Map> rows, int from, int to, {bool picker = false}) async {
    if (from == to) return;
    // Equal sort numbers need a fresh one-based order before swapping.
    final segment = rows.getRange(from < to ? from : to, (from > to ? from : to) + 1);
    final tied = segment.map((row) => row['order']).toSet().length != segment.length;
    final move = ruleMove({
      'revision': 0, 'direction': 0, 'books': false, 'picker': picker || tied, 'filtered': false,
    }, rows, from, to);
    await _call(toc ? 'txtTocRules' : 'dictRules', [
      {
        'action': 'move',
        'expected': [for (final row in rows) [row['id'], row['order']]],
        'orders': move['orders'],
      },
    ]);
  }
  Future<void> editKey(Map edit) => _call('keyboard', [edit]);
  Future<List> replacements() async => await _call('replacements');
  Future<List> searchSources(String groups) async => await _call('searchSources', groups);
  Future<void> saveQuery(String term) => _call('recordQuery', [term, DateTime.now().millisecondsSinceEpoch]);
  Future<void> deleteHistory(Map row) => _call('deleteHistory', [row['word'], row['usage'], row['lastUseTime']]);
  Future<void> clearHistory() => _call('clearHistory');
  Future<void> clearRssHistory() => _call('clearRssHistory');
  Future<void> clearRecords() => _call('clearRecords');
  Future<void> removeRecord(String title) => _call('deleteRecord', [title]);
  Future<void> removeMark(int time) => _call('deleteBookmark', [time]);
  Future<void> editMark(int time, String text, String note) => _call('editBookmark', [text, note, time]);
  Future<void> removeFavorite(Map item) => _call('deleteFavorite', [item['origin'], item['link']]);
  Future<void> editFavorite(Map item, String title, String group) =>
      _call('editFavorite', [title, group, DateTime.now().millisecondsSinceEpoch, item['origin'], item['link']]);
  Future<void> deleteFavoriteGroup(String group) => _call('deleteFavoriteGroup', [group]);
  Future<void> clearFavorites() => _call('clearFavorites');
  Future<void> deleteServer(int id) => _call('deleteServer', [id]);
  Future<void> elapsed(String name, int start, int end) => _call('elapsed', [name, start, end]);
  Future<void> moveTop(String url) => _call('moveTop', [url, DateTime.now().millisecondsSinceEpoch]);
  Future<void> progress(Map book, Map chapter, int offset, int time, {int? audioDuration}) => _call('progress', [
    book['bookUrl'],
    book['origin'],
    book['type'],
    chapter['url'],
    chapter['index'],
    offset,
    time,
    ?audioDuration,
  ]);

  Future<List> unpack(String url) async => await _call('unpack', [url]);
  Future<String> importLocal(String url, String filename, {
    int? pages, Map? previous, String? charset, String? archiveName, int? remoteRevision, Map<int, String> groups = const {},
    Map? webFile,
  }) async {
    final credits = previous == null ? await importFilenameRule(filename, bookImportFileName) : null;
    final options = {
      'credits': ?credits,
      'charset': ?charset,
      'remoteRevision': ?remoteRevision,
      'archiveName': ?archiveName,
      'webFile': ?webFile,
      if (pages != null && !showChapterTitle) 'pdfTitleHidden': true,
      if (groups.isNotEmpty) 'groups': {for (final group in groups.entries) group.key.toString(): group.value},
    };
    return await _call(previous == null ? 'importLocal' : 'attachLocal', [
      url, filename, DateTime.now().millisecondsSinceEpoch, pages,
      if (previous != null) [previous['bookUrl'], previous['name'], previous['author']]
      else if (options.isNotEmpty) null,
      if (options.isNotEmpty) options,
    ]);
  }
  Future<List?> downloadRange(String url) async => await _call('downloadRange', [url]);
  Future<void> saveDownloadRange(String url, String first, String last) =>
      _call('saveDownloadRange', [url, first, last]);
  Future<Set<int>> cachedPages(String url) async => Set<int>.from(await _call('cachedPages', [url]));
  Future<Set<int>> pictureChapters(String url) async => Set<int>.from(await _call('pictureChapters', [url]));
  Future<String?> chapterEdit(Map row) async =>
      await _call('chapterEdit', [row['bookUrl'], row['index'], row['url']]);

  Future<void> editChapter(Map row, String? previous, String title, String? body) {
    final original = row['rawTitle'] ?? row['title'];
    return _call('editChapter', [
      row['bookUrl'], row['index'], row['url'], previous, body,
      title == original ? null : [original, title],
      _tocCountWords,
    ]);
  }

  Future<void> bookSpeech(Map book, String? engine) =>
      _call('bookSpeech', [book['bookUrl'], book['origin'], book['readConfig'], engine]);

  Future<void> bookAnimation(Map book, int? mode) =>
      _call('bookAnimation', [book['bookUrl'], book['origin'], book['readConfig'], mode]);

  Future<void> bookImageStyle(Map book, String style) =>
      _call('bookImageStyle', [book['bookUrl'], book['origin'], book['readConfig'], style]);

  Future<void> bookEpubTag(Map book, int tag) =>
      _call('bookEpubTag', [book['bookUrl'], book['origin'], book['readConfig'], tag]);

  Future<void> keepTitle(Map row, bool keep) =>
      _call('keepTitle', [row['bookUrl'], row['index'], row['url'], keep]);

  Future<void> bookSimulation(Map book, int? first, int? daily, bool enabled, DateTime date) =>
      _call('bookSimulation', {
        'book': _identity(book), 'config': book['readConfig'], 'enabled': enabled,
        'date': [date.year, date.month, date.day], 'start': first, 'daily': daily,
      });

  Future<void> bookReflow(Map book, bool enabled) =>
      _call('bookReflow', [book['bookUrl'], book['origin'], book['readConfig'], enabled]);

  Future<void> bookReplace(Map book, bool enabled) =>
      _call('bookReplace', [book['bookUrl'], book['origin'], book['readConfig'], enabled]);

  Future<String?> cachedText(Map chapter) async =>
      await _call('cachedText', [chapter['bookUrl'], chapter['index'], chapter['url']]);
  Future<ChapterContent?> cachedChapter(Map chapter) async {
    final row = await _call('cachedChapter', [chapter['bookUrl'], chapter['index'], chapter['url']]);
    return row == null ? null : ChapterContent.fromList(row);
  }
  Future<List> mediaList(String url) async => await _call('cachedMedia', [url]);
  Future<List> liveMedia() async => await _call('liveMedia');
  Future<void> cacheMedia(Map source, Map chapter, String info, {ChapterContent? page}) =>
      _cache('cacheMedia', source, chapter, info, page);
  Future<void> mediaChapter(Map source, Map chapter, Map<String, String?> changes) => _call('mediaChapter', [
    chapter['bookUrl'], chapter['index'], chapter['url'], source['bookSourceUrl'], source['lastUpdateTime'], changes,
  ]);
  Future<bool> prefetchText(Map source, Map chapter, ChapterContent page) async =>
      await _cache('prefetchText', source, chapter, page.text, page) == 1;
  Future<void> cacheText(Map source, Map chapter, ChapterContent page, {ChapterRefresh? refresh}) =>
      _cache(switch (refresh) {
        ChapterRefresh.after => 'refreshAfter',
        ChapterRefresh.all => 'refreshAll',
        _ => 'cacheText',
      }, source, chapter, page.text, page);
  Future<dynamic> _cache(String action, Map source, Map chapter, String text, ChapterContent? page) => _call(action, [
    chapter['bookUrl'],
    chapter['index'],
    chapter['url'],
    source['bookSourceUrl'],
    source['lastUpdateTime'],
    text,
    if (page != null) [page.images, page.anchors],
    if (action != 'cacheMedia') _tocCountWords,
    if (action != 'cacheMedia' && page?.changes != null) page!.changes,
  ]);
  Future<void> clearPrefetch() => _call('clearPrefetch');
  Future<void> clearText(String url) => _call('clearText', [url]);
  Future<void> clearSelectedCache(List<Map> books) => _call('clearSelectedCache', books.map(_identity).toList());
  Future<List<List<int>>> epubPlan(String scope, int count, int size) async {
    final List parts = await _call('epubPlan', [scope, count, size]);
    return [for (final List part in parts) List<int>.from(part)];
  }

  Future<String> exportText(Map book, List<Map> chapters, bool epub, String uuid,
      {int? volume, List<List<String>>? assets, Uint8List? cover, List<String>? textLayout}) async {
    final mode = chineseConverter;
    if (mode != 0) await renderChapter('', mode, 0);
    return await _call('exportText', [
      book['bookUrl'],
      book['origin'],
      book['name'],
      book['author'],
      (book['customIntro'] ?? '').isEmpty ? book['intro'] ?? '' : book['customIntro'],
      DateTime.now().toUtc().toIso8601String().substring(0, 10),
      uuid,
      epub,
      [
        for (final chapter in chapters)
          [chapter['index'], chapter['url'], chapter['rawTitle'] ?? chapter['title'], chapter['isVolume'] == 1],
      ],
      exportNoChapterName,
      !exportUseReplace,
      exportCharset,
      await exportFilename(book['name'], book['author'],
          volume == null ? bookExportFileName : episodeExportFileName, volume: volume),
      exportPictureFile,
      bookAuthor(book['author']),
      assets,
      cover == null ? null : base64Encode(cover),
      parallelExportBook,
      book['kind']?.toString() ?? '',
      book['wordCount']?.toString() ?? '',
      defaultBookReplacement(book, replaceEnableDefault),
      textLayout,
      mode,
    ]);
  }
  Future<ChapterContent> chapterPage(Map entry) async =>
      ChapterContent.fromList(await _call('chapterPage', [entry['bookUrl'], entry['index'], entry['url']]));
  Future<Uint8List> epubImage(String url, String name) async =>
      base64Decode(await _call('epubImage', [url, name]));
  Future<String> localChapter(Map entry) async =>
      await _call('localChapter', [entry['bookUrl'], entry['index'], entry['url']]);
  Future<String> originalChapter(Map entry) async =>
      await _call('originalChapter', [entry['bookUrl'], entry['index'], entry['url']]);
  Future<void> removeBook(Map book) =>
      _call('removeBook', [book['bookUrl'], book['origin'], book['name'], book['author']]);
  Future<void> bookmark(Map chapter, int position, String text, String note) => _call('addBookmark', [
    chapter['bookUrl'],
    chapter['index'],
    chapter['url'],
    position,
    text,
    note,
    DateTime.now().millisecondsSinceEpoch,
  ]);
  Future<void> assignGroups(List<Map> books, List<Map> groups, int mask, bool append) => _call('assignGroups', [
    [
      for (final book in books)
        [..._identity(book), book['origin'] == 'loc_book' || (book['type'] as int) & 256 != 0],
    ],
    mask,
    {
      for (final group in groups)
        if (mask & (group['groupId'] as int) != 0) group['groupId'].toString(): group['groupName'],
    },
    append,
  ]);
  Future<void> updates(List<String> urls, bool enabled) => _call('setUpdates', [urls, enabled]);
  Future<void> saveGroup(Map? original, String name, int sort, bool refresh, String? cover) =>
      _call('saveGroup', [original == null ? null : _group(original), name, sort, refresh, cover]);
  Future<void> removeGroup(Map group) => _call('deleteGroup', [_group(group)]);
  List _group(Map item) => [
    item['groupId'],
    item['groupName'],
    item['cover'],
    item['order'],
    item['enableRefresh'] == 1,
    item['show'] == 1,
    item['bookSort'],
  ];

  Future<Map> reader(String mode, String url, {int? active}) async {
    if (!const {'text', 'audio', 'manga', 'cache'}.contains(mode)) {
      throw ArgumentError.value(mode, 'mode');
    }
    final date = DateTime.now();
    final List data = await _call(mode, [
      url,
      active,
      [date.year, date.month, date.day],
    ]);
    if (data.isEmpty) throw const FormatException('未找到书籍');
    final row = data[5] == null ? null : _rows(data[5]).firstOrNull;
    return {
      'count': data[0],
      'index': data[1],
      'visible': data[2],
      'position': data[3],
      'book': _rows(data[4]).single,
      'source': row == null ? null : await runtimeSource(row),
      if (data.length > 6) 'chapter': _rows(data[6]).firstOrNull,
    };
  }
}
