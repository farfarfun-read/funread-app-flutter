part of 'library_home.dart';

String? sharedValue(Intent? intent) {
  final extras = intent?.extra;
  final value = switch (intent?.action) {
    'android.intent.action.VIEW' => intent?.data,
    'android.intent.action.SEND' => extras?['android.intent.extra.STREAM'] ?? extras?['android.intent.extra.TEXT'],
    'android.intent.action.PROCESS_TEXT' => extras?['android.intent.extra.PROCESS_TEXT'],
    _ => null,
  };
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

// Cold starts and singleTask deliveries both arrive via receive_intent.
// Leave all document and source validation to the same reader entry point.
Future<bool> dispatchLibraryIntent(Intent? event, {
  required Future<void> Function() webPanel,
  required Future<void> Function(String value, {required bool document}) handle,
}) async {
  if (event?.action == 'android.intent.action.MAIN' && event?.extra?['route'] == webPanelRoute) {
    await webPanel();
    return true;
  }
  final text = sharedValue(event);
  if (text == null) return false;
  final document = event?.action == 'android.intent.action.VIEW' ||
      (event?.action == 'android.intent.action.SEND' && event?.extra?['android.intent.extra.STREAM'] is String);
  await handle(text, document: document);
  return true;
}

String _importSource(Uri uri) {
  try {
    if (uri.scheme != 'funread' || uri.userInfo.isNotEmpty || uri.hasPort) throw const FormatException();
    final values = uri.queryParametersAll['src'];
    if (values == null || values.length != 1) throw const FormatException();
    return values.single.trim();
  } on FormatException {
    throw const FormatException('无效的导入链接');
  }
}

String importTarget(Uri uri) {
  try {
    final src = _importSource(uri);
    if (src.startsWith('[') || src.startsWith('{')) return src;
    return sourceUri(src).toString();
  } on FormatException {
    throw const FormatException('无效的导入链接');
  }
}

// AddToBookshelfDialog reads UrlOption.origin as a source preference. The
// incoming link must never supply request headers, scripts or a request body.
({Uri target, String? preferred}) sharedBookAddress(Uri uri) {
  try {
    if (importRoute(uri) != 'addToBookshelf') throw const FormatException();
    final raw = _importSource(uri);
    final separator = raw.indexOf(RegExp(r',\s*\{'));
    if (separator < 0) return (target: sourceUri(raw), preferred: null);
    final options = jsonDecode(raw.substring(separator + 1));
    if (options is! Map || options.length != 1 || options['origin'] is! String) throw const FormatException();
    final String preferred = options['origin'].trim();
    sourceUri(preferred);
    return (target: sourceUri(raw.substring(0, separator)), preferred: preferred);
  } on FormatException {
    throw const FormatException('无效的书籍链接');
  }
}

Future<String?> readRuleInput(String text, String? expected, Future<bool> Function(String origin) confirm, {
  Future<String?> Function(String url) fetch = sourceJson,
  bool confirmedFirst = false,
}) async {
  if (text.length > 8 << 20) throw const FormatException('导入内容过大');
  text = text.trim();
  if (text.startsWith('funread://')) {
    final uri = Uri.tryParse(text);
    if (uri == null) throw const FormatException('无效的导入链接');
    final route = importRoute(uri);
    if (route != expected && route != 'detect') throw const FormatException('导入类型与当前规则不符');
    text = importTarget(uri);
    confirmedFirst = false;
  }
  // Source dialogs parse downloads directly. Only rule dialogs recurse into returned URLs.
  final source = const {'bookSource', 'rssSource', 'sources'}.contains(expected);
  return linkedJsonDocument(text, confirm, fetch: fetch, confirmedFirst: confirmedFirst, followLinks: !source);
}

Future<String> defaultRuleInput(String kind) async {
  if (kind == 'httpTts') return defaultSpeechInput();
  final path = switch (kind) {
    'txtRule' => '$_assets/defaultData/txtTocRule.json',
    'dictRule' => _dictRules,
    _ => throw const FormatException('没有此类型的默认规则'),
  };
  return rootBundle.loadString(path);
}

String sharedFilename(Uri uri, String? displayName) {
  final segment = uri.pathSegments.lastOrNull?.split('/').last;
  for (final candidate in [displayName, if (segment?.contains('.') == true) segment]) {
    final name = candidate?.trim() ?? '';
    if (name.isEmpty || name.length > 512 || name.startsWith('.') ||
        name.contains(RegExp(r'[/\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'))) {
      continue;
    }
    const extensions = [...bookExtensions, ...archiveExtensions, 'json'];
    if (!name.contains('.') || extensions.contains(name.split('.').last.toLowerCase())) return name;
  }
  return '书籍';
}

String sharedExtension(List<int> bytes) {
  final header = String.fromCharCodes(bytes);
  if (header.startsWith('PK\x03\x04')) {
    return header.length >= 30 && header.startsWith('mimetypeapplication/epub+zip', 30) ? 'epub' : 'zip';
  }
  if (header.startsWith('Rar!\x1a\x07')) return 'rar';
  if (header.startsWith('7z\xbc\xaf\x27\x1c')) return '7z';
  if (header.startsWith('%PDF-')) return 'pdf';
  if (header.length >= 60 && header.startsWith('BOOKMOBI', 60)) return 'mobi';
  if (header.startsWith('\x89\x9b\x9a\xde')) return 'umd';
  return 'txt';
}

bool sharedConfig(String text) {
  try {
    final value = jsonDecode(text);
    if (value is Map && value['sourceUrls'] is List && value['sourceUrls'].isNotEmpty) return true;
    final rows = value is List ? value : [value];
    if (rows.isEmpty || rows.first is! Map) return false;
    final Map first = rows.first;
    return importKind(first.keys.cast<String>().toList()).isNotEmpty ||
        value is List && first['name'] is String && first.keys.every(const {'name', 'author', 'intro'}.contains);
  } on FormatException {
    return false;
  }
}

Future<List<Map>?> downloadSourceList(List urls, {
  String? expected, required Future<bool> Function(List<String>) confirm,
}) async {
  if (expected != null && !const {'bookSource', 'rssSource', 'sources'}.contains(expected)) {
    throw const FormatException('下载内容与所选订阅类型不一致');
  }
  if (urls.isEmpty || urls.any((url) => url is! String)) throw const FormatException('来源地址列表无效');
  final addresses = [for (final url in urls) sourceUri(url).toString()];
  if (!await confirm(addresses)) return null;
  final rows = <Map>[];
  var kind = expected == 'sources' ? null : expected;
  var bytes = 0;
  for (final address in addresses) {
    final text = await sourceJson(address);
    bytes += utf8.encode(text).length;
    if (bytes > 32 << 20) throw const FormatException('来源文件过大');
    // Only the confirmed addresses may trigger requests. Each response must be a source array.
    final items = jsonDecode(text);
    if (items is! List) throw const FormatException('来源格式无效');
    for (final item in items) {
      if (item is! Map) throw const FormatException('来源格式无效');
      final type = importKind(item.keys.cast<String>().toList());
      kind ??= type;
      if (type != kind || type != 'bookSource' && type != 'rssSource') {
        throw const FormatException('下载内容与所选订阅类型不一致');
      }
      rows.add(normalizeBookSource(item));
    }
  }
  if (rows.isEmpty) throw const FormatException('配置为空');
  return rows;
}

Future<({int saved, List<String> blocked})> saveImportedSources(
    Library db, bool rss, List<List<Map?>> pairs, {AssetBundle? assets}) async {
  final text = await (assets ?? rootBundle).loadString('$_assets/18PlusList.txt');
  final restricted = {
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) utf8.decode(base64Decode(line.trim())),
  };
  final accepted = <List<Map?>>[], blocked = <String>[];
  final web = RegExp(r'^https?://', caseSensitive: false);
  final separator = RegExp(r'//|\.');
  for (final pair in pairs) {
    final row = pair.last!;
    final String url = row[rss ? 'sourceUrl' : 'bookSourceUrl'];
    // SourceHelp compares the final two components of NetworkUtils.getBaseUrl.
    if (url.length >= 9 && web.hasMatch(url)) {
      final end = url.indexOf('/', 9);
      final parts = (end < 0 ? url : url.substring(0, end)).split(separator);
      if (parts.length > 2 && restricted.contains('${parts[parts.length - 2]}.${parts.last}')) {
        blocked.add(row[rss ? 'sourceName' : 'bookSourceName']);
        continue;
      }
    }
    accepted.add(pair);
  }
  final saved = accepted.isEmpty ? 0 : await db.reviewSources(rss, accepted);
  return (saved: saved, blocked: blocked);
}

bool matchesBookLink(Map source, Uri link) {
  if (source['enabled'] != 1 && source['enabled'] != true) return false;
  final root = Uri.tryParse(source['bookSourceUrl'] ?? '');
  return root != null && root.host.isNotEmpty && root.userInfo.isEmpty &&
      root.scheme == link.scheme && root.host == link.host && root.port == link.port &&
      link.userInfo.isEmpty && const {'http', 'https'}.contains(link.scheme) && source['ruleBookInfo'] != null;
}

Future<List<Map>> sharedBookSources(Uri target, List<Map> rows, {String? preferred}) async {
  sourceUri(target.toString());
  final enabled = rows.where((row) => (row['enabled'] == 1 || row['enabled'] == true) &&
      row['ruleBookInfo'] != null && row['bookSourceUrl'] is String &&
      Uri.tryParse(row['bookSourceUrl'])?.userInfo.isEmpty == true);
  final candidates = <String, Map>{};
  void add(Map source) => candidates.putIfAbsent(source['bookSourceUrl'], () => source);
  final sameSite = enabled.where((row) => matchesBookLink(row, target));
  for (final row in sameSite) {
    if (row['bookSourceUrl'] == target.origin) add(row);
  }
  for (final row in await _patternSources(target, enabled)) {
    add(row);
  }
  // An origin hint can prioritize an eligible source, never authorize an
  // unrelated origin or an inactive rule to handle an external link.
  sameSite.forEach(add);
  final first = candidates.remove(preferred);
  return [?first, ...candidates.values];
}

extension _Incoming on _LibraryHomeState {
  Future<void> _importLinked(String text, {String? expected, bool confirmedFirst = false}) async {
    if (!mounted) return;
    Map? layout;
    Future<String?> fetch(String url) async {
      if (expected != null) return sourceJson(url);
      final result = await sourceConfigDocument(url);
      layout = result.layout;
      return result.json;
    }
    final body = await readRuleInput(text, expected, (origin) async =>
        mounted && await _confirm('从 $origin 下载配置？请确认来源可信。') && mounted,
        fetch: fetch, confirmedFirst: confirmedFirst);
    if (!mounted) return;
    if (layout != null) return _applyLayout(layout!);
    if (body != null) await _importJson(body, expected: expected);
  }

  Future<void> _importConfigArchive(Uint8List data) async {
    final result = await sharedConfigArchive(data);
    if (!mounted) return;
    if (result.layout case final Map package) return _applyLayout(package);
    await _importJson(result.json!);
  }

  Future<bool> _listen() async {
    if (!Platform.isAndroid) return false;
    Future<bool> receive(Intent? event) async =>
        mounted && await dispatchLibraryIntent(event, webPanel: _webPanel, handle: _handle);
    try {
      _intents = ReceiveIntent.receivedIntentStream.listen(receive, onError: _report);
      return await receive(await ReceiveIntent.getInitialIntent());
    } catch (error) {
      _report(error);
    }
    return false;
  }

  Future<void> _scan() async {
    final value = await scanText(context, _colors);
    if (!mounted) return;
    if (value == null) return;
    await _handle(value);
  }

  Uri? get _bookFolder => savedBookFolder(_options['defaultBookTreeUri']);

  Future<Uri?> _chooseBookFolder() async {
    try {
      final choice = await pickExportDirectory(context, _colors,
          title: _label('select_book_folder', '选择保存书籍的文件夹'));
      if (choice == null) return null;
      final folder = savedBookFolder(choice.$1.toString());
      if (folder == null || !await retainBookExportFolder(folder)) {
        throw const FileSystemException('此文件夹无法保留读写授权，请重新选择');
      }
      return folder;
    } catch (error) {
      _report(error);
      return null;
    }
  }

  Future<void> _document(Uri uri) async {
    if (uri.scheme != 'content' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.host.startsWith('com.farfarfun.funread.flutter')) {
      throw const FormatException('只允许打开系统分享的外部文件');
    }
    var name = sharedFilename(uri, await documentDisplayName(uri));
    if (!mounted) return;
    bool isJson() => RegExp(r'\.json(?:\.zip)?$', caseSensitive: false).hasMatch(name);
    var folder = _bookFolder;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('导入分享文件'),
        scrollable: true,
        content: StatefulBuilder(builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              initialValue: name,
              onChanged: (value) => update(() => name = value.trim()),
              decoration: const InputDecoration(labelText: '文件名（无扩展名时自动识别）', helperText: '请确认文件来自可信应用'),
            ),
            if (!isJson()) ...[
              TextButton.icon(
                icon: const Icon(Icons.folder_open),
                label: Text(_label('book_tree_uri_t', '书籍保存位置')),
                onPressed: () async {
                  final choice = await _chooseBookFolder();
                  if (choice != null && context.mounted) update(() => folder = choice);
                },
              ),
              Text(folder == null ? '仅保存到应用内' : '同时保留原文件至 $folder'),
            ],
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('导入')),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    Stream<List<int>> contents() async* {
      var length = 0;
      await for (final part in UriContent().getContentStream(uri)) {
        length += part.length;
        if (length > (isJson() ? 8 : 512) << 20) throw const FormatException('文件过大');
        yield part;
      }
    }

    if (isJson()) {
      final data = BytesBuilder(copy: false);
      await for (final chunk in contents()) {
        data.add(chunk);
      }
      await _importJson(await sharedJsonDocument(data.takeBytes()));
      return;
    }
    final stage = await _directory.createTemp();
    try {
      final file = File('${stage.path}/shared');
      await contents().pipe(file.openWrite());
      if (!name.contains('.')) {
        final header = await file.openRead(0, 96).expand((chunk) => chunk).toList();
        final extension = sharedExtension(header);
        if (extension == 'txt' && await file.length() <= 8 << 20 &&
            RegExp(r'^\s*[\[{]').hasMatch(utf8.decode(header, allowMalformed: true))) {
          final text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
          if (!text.contains('\uFFFD') && sharedConfig(text)) {
            await _importJson(text);
            return;
          }
        }
        name = '$name.$extension';
      }
      Future<void> saveOriginal(File source) async {
        final target = folder;
        if (target == null) return;
        try {
          await saveSharedBook(source, name, target, library: _directory);
          if (target != _bookFolder && mounted) await _save('defaultBookTreeUri', target.toString());
        } on FileSystemException catch (error) {
          _report('已导入书架，另存原文件失败。请检查保存位置和同名文件。  $error');
        }
      }
      Future<void> move(String path) async {
        await file.rename(path);
      }
      if (archiveExtensions.contains(name.split('.').last.toLowerCase())) {
        await _importArchive(move, archiveName: name, onImported: saveOriginal);
      } else {
        final url = await importPrivateBook(db, _directory, name, move);
        await saveOriginal(File(url));
        if (mounted) await _read(url);
      }
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _addLink(Uri target, {bool useRules = false, String? preferred}) async {
    final url = target.toString();
    final existing = await db.book(url);
    if (!mounted) return;
    if (existing != null && (existing['type'] as int) & 1024 == 0) return _info(url);
    final rows = await db.allSources(false);
    final sources = useRules ? await sharedBookSources(target, rows, preferred: preferred)
        : rows.where((s) => matchesBookLink(s, target)).toList();
    if (!mounted) return;
    if (sources.isEmpty) throw const FormatException('没有匹配该地址的已启用书源');
    final selected = await showDialog<List<Map>>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('选择书源预览详情'),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text('将使用所选书源访问 ${target.origin}')),
          if (useRules && sources.length > 1)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, sources), child: const Text('依次尝试下列书源')),
          for (final source in sources)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, [source]), child: Text(source['bookSourceName'])),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    final current = await db.book(url);
    if (!mounted) return;
    if (current != null && (current['type'] as int) & 1024 == 0) return _info(url);
    await _showInfo(linkPreview: true, matches: [
      for (final source in selected)
        (source, {
          'bookUrl': url, 'name': '', 'author': '',
          'origin': source['bookSourceUrl'], 'originName': source['bookSourceName'],
        }),
    ]);
  }

  Future<void> _handle(String text, {bool document = false}) async {
    if (_handling || !mounted) return;
    _handling = true;
    try {
      if (text.length > 8 << 20) throw const FormatException('分享内容过长');
      if (text.startsWith('[') || text.startsWith('{')) {
        await _importJson(text);
        return;
      }
      final uri = Uri.tryParse(text);
      if (document && uri?.scheme == 'content') {
        await _document(uri!);
        return;
      }
      if (uri?.scheme == 'funread') {
        final route = importRoute(uri!);
        final expected = route == 'detect' ? null : route;
        if (route == 'addToBookshelf') {
          final address = sharedBookAddress(uri);
          await _addLink(address.target, useRules: true, preferred: address.preferred);
          return;
        }
        final target = importTarget(uri);
        if (route == 'readConfig') {
          final origin = sourceUri(target).origin;
          if (!await _confirm('从 $origin 下载排版？请确认来源可信。') || !mounted) return;
          await _applyLayout(await readerPackage(await sourceConfigBytes(target)));
          return;
        }
        await _importLinked(target, expected: expected);
        return;
      }
      if (uri != null && ['http', 'https'].contains(uri.scheme)) {
        final target = sourceUri(text);
        final choice = await showDialog<String>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: Text(target.host),
            children: [
              Padding(padding: const EdgeInsets.all(16), child: SelectableText(text)),
              for (final label in ['打开网页', '加入书架', '导入配置', '添加 RSS 订阅'])
                SimpleDialogOption(onPressed: () => Navigator.pop(dialog, label), child: Text(label)),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        if (choice == '打开网页') {
          await openWeb(context, db, target.host, text);
        } else if (choice == '加入书架') {
          await _addLink(target);
        } else if (choice == '添加 RSS 订阅') {
          await db.importSources(true, false, [
            {'sourceName': target.host, 'sourceUrl': text},
          ]);
          _report('已处理订阅');
        } else {
          await _importLinked(text, confirmedFirst: true);
        }
        return;
      }
      if (uri?.hasScheme == true) throw const FormatException('无法打开该协议');
      if (text.length > 512) throw const FormatException('搜索关键词过长');
      if (!await _confirm('使用已启用的书源搜索「$text」？') || !mounted) return;
      await _search(text);
    } catch (error) {
      _report(error);
    } finally {
      _handling = false;
    }
  }

  Future<void> _applyLayout(Map package) async {
    if (!mounted) return;
    final Map config = package['config'], assets = package['assets'];
    final size = config['textSize'];
    final Map current = _options['readingStyle'] ?? const {};
    final style = importedLayout(current, config, assets);
    final List previous = current['styles'] ?? defaultPapers;
    final replaced = [
      for (final mode in ['day', 'night'])
        if (style[mode] < previous.length) previous[style[mode]]['name'],
    ];
    if (!mounted || !await _confirm('应用《${config['name']}》的排版和日夜主题？'
        '${replaced.isEmpty ? '' : '将替换同名主题：${replaced.join('、')}。'}'
        '${assets.containsKey('textFont') ? '排版包包含自选字体，请确认文件可信。' : ''}') || !mounted) {
      return;
    }
    final stage = await Directory(db.directoryPath).createTemp();
    try {
      final papers = <String>[];
      for (final (field, mode) in [('bgStr', 'day'), ('bgStrNight', 'night')]) {
        if (assets[field] case final String data) {
          final int slot = style['styles'][style[mode]]['slot'] ?? style[mode];
          await savePaper(stage.path, slot, XFile.fromData(base64Decode(data)));
          papers.add('paper-$slot');
        }
      }
      if (assets['textFont'] case final String data) {
        await saveReaderFont(db.directoryPath, style, XFile.fromData(base64Decode(data)));
      }
      for (final name in papers) {
        final file = await File('${stage.path}/$name').rename('${db.directoryPath}/$name');
        await FileImage(file).evict();
      }
    } finally {
      await stage.delete(recursive: true);
    }
    if (!mounted) return;
    if (size is int && size >= 5 && size <= 50) _options['fontSize'] = size.toDouble();
    await _save('readingStyle', style);
    _report('已导入排版');
  }

  Future<void> _importJson(String text, {String? expected}) async {
    if (!mounted) return;
    final data = jsonDecode(text);
    List<Map> rows;
    if (data is Map && data['sourceUrls'] is List && importKind(data.keys.cast<String>().toList()).isEmpty) {
      final batch = await downloadSourceList(data['sourceUrls'], expected: expected,
        confirm: (urls) async => await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('确认在线导入'),
            content: SingleChildScrollView(child: Text('从以下 ${urls.length} 个地址下载配置？请确认来源可信。\n\n${urls.join('\n\n')}')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('确定')),
            ],
          ),
        ) == true,
      );
      if (!mounted || batch == null) return;
      rows = batch;
    } else {
      rows = (data is List ? data : [data]).cast<Map>().map(normalizeBookSource).toList();
    }
    if (rows.isEmpty) throw const FormatException('配置为空');
    if (expected == null && data is List && rows.every((row) =>
        row.containsKey('name') && row.keys.every(const {'name', 'author', 'intro'}.contains))) {
      await _importList(rows);
      return;
    }
    final kinds = rows.map((row) => importKind(row.keys.cast<String>().toList())).toSet();
    if (kinds.length != 1 || kinds.single.isEmpty) throw const FormatException('配置类型无效或混合了不同类型');
    final kind = kinds.single;
    if (expected == 'sources' ? !{'bookSource', 'rssSource'}.contains(kind) : expected != null && expected != kind) {
      throw const FormatException('下载内容与所选订阅类型不一致');
    }
    if (kind == 'replaceRule') {
      rows = await replacementImportRows(data);
      if (rows.isEmpty) throw const FormatException('没有有效的替换规则');
      if (!mounted) return;
    } else if (kind == 'httpTts') {
      final defaults = await speechDefaults();
      rows = [for (final row in rows) compatibleSpeechEngine(row, defaults)];
    }
    final rss = kind == 'rssSource';
    final source = kind == 'bookSource' || rss;
    final previous = <String, Map>{};
    if (source) {
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      final name = rss ? 'sourceName' : 'bookSourceName';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      if (rows.any((r) => r[key] is! String || r[name] is! String ||
          r[group] != null && r[group] is! String)) {
        throw const FormatException('来源格式无效');
      }
      for (final row in await db.allSources(rss)) {
        previous[row[key]] = row;
      }
    } else {
      for (final row in rows) {
        importIdentity(kind, row);
      }
      final List existing = switch (kind) {
        'theme' => _options['themeConfig'] ?? const [],
        'replaceRule' => await db.replacements(),
        'txtRule' => await db.rules('txtTocRules'),
        'dictRule' => await db.rules('dictRules'),
        'httpTts' => await db.speechEngines(),
        _ => throw const FormatException('未知配置类型'),
      };
      for (final row in existing) {
        if (kind == 'theme' && row['themeName'] == '') continue;
        previous[importIdentity(kind, row)!] = row;
      }
    }
    final versions = <String, int>{};
    if (source || kind == 'httpTts') {
      final keys = rows.map((row) => importIdentity(kind, row)).whereType<String>().where(previous.containsKey).toSet();
      final times = await db.importVersions(kind, [for (final key in keys) previous[key]!]);
      versions.addAll(Map.fromIterables(keys, times));
    }
    if (!mounted) return;
    late ({int saved, List<String> blocked}) imported;
    late ({int saved, bool cleared}) speech;
    final panel = ReaderTheme(config: _colors, child: ImportRowsPanel(
      kind: kind, rows: rows, options: _options, previous: previous, versions: versions,
      onOptionChanged: source ? (key, value) => unawaited(_save(key, value)) : null,
      saveSources: source ? (pairs) async { imported = await saveImportedSources(db, rss, pairs); }
          : kind == 'httpTts' ? (pairs) async { speech = await saveImportedSpeech(db, pairs); } : null,
    ));
    // OnLineImportActivity and FileAssociationActivity place activity_translucence behind the dialog.
    final dim = displayMode(_options) == '3' ? Colors.transparent : const Color(0x99000000);
    final result = await showDialog<(List<List<Map?>>, Map<String, bool>)>(
      context: context,
      barrierDismissible: false,
      barrierColor: _handling ? Color.alphaBlend(dim, const Color(0x50000000)) : dim,
      builder: (_) => panel,
    );
    if (result == null || !mounted) return;
    if (source) {
      final (:saved, :blocked) = imported;
      if (blocked.isNotEmpty) {
        final names = blocked.length == 1 ? blocked.first : '${blocked.first}等${blocked.length}个来源';
        _report('$names是18+网址,禁止导入.');
      }
      if (saved != 0) _report(rss ? '已保存 $saved 个订阅源' : '已保存 $saved 个书源，可在我的 → 书源管理中查看');
      return;
    }
    if (kind == 'httpTts') {
      _report('已导入 ${speech.saved} 条规则${speech.cleared ? '' : '，旧登录已失效，但未能清除本机记录'}');
    } else if (kind == 'theme') {
      final selected = [for (final pair in result.$1) pair.last!];
      final themes = mergeThemes(previous, selected);
      await _save('themeConfig', themes);
      if (mounted) await _theme([for (final row in selected) themes.singleWhere((t) => t['themeName'] == row['themeName'])]);
    } else {
      final count = await db.reviewRules(kind, result.$1);
      _report('已导入 $count 条规则');
    }
  }

  Future<void> _theme([List<Map>? presets]) async {
    try {
      final saved = (_options['themeConfig'] as List? ?? const []).cast<Map>();
      final themes = presets ?? [
        ...saved,
        ...(jsonDecode(await rootBundle.loadString('$_assets/defaultData/themeConfig.json')) as List).cast<Map>(),
      ];
      if (!mounted) return;
      final selected = await showDialog<Map>(
        context: context,
        builder: (dialog) => SimpleDialog(
          contentPadding: EdgeInsets.zero,
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
          title: Text(_label('theme_list', '主题列表')),
          children: [
            if (presets == null)
              ListTile(
                title: const Text('剪贴板导入'),
                leading: const Icon(Icons.content_paste),
                onTap: () => Navigator.pop(dialog, const {'import': true}),
              ),
            for (final row in themes)
              ListTile(
                contentPadding: const EdgeInsets.only(left: 12),
                leading: CircleAvatar(radius: 12, backgroundColor: Color(themeColor(row['primaryColor']) ?? 0xff388e65)),
                title: Text(row['themeName'].toString()),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: '分享', icon: const Icon(Icons.share), onPressed: () async {
                    try {
                      await SharePlus.instance.share(ShareParams(text: jsonEncode([row])));
                    } catch (error) {
                      _report(error);
                    }
                  }),
                  if (saved.contains(row))
                    IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline),
                        onPressed: () => Navigator.pop(dialog, {'delete': row})),
                ]),
                onTap: () => Navigator.pop(dialog, row),
              ),
          ],
        ),
      );
      if (!mounted || selected == null) return;
      if (selected['import'] == true) {
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (text == null || text.isEmpty) throw const FormatException('剪贴板为空');
        await _importLinked(text, expected: 'theme');
        return;
      }
      if (selected['delete'] case final Map row) {
        if (await _confirm('删除主题「${row['themeName']}」？') && mounted) {
          await _save('themeConfig', saved.where((item) => item != row).toList());
          if (mounted) await _theme();
        }
        return;
      }
      final dark = selected['isNightTheme'] == true;
      _options[dark ? 'nightPalette' : 'dayPalette'] = {
        for (final entry in themeFields.entries)
          if (themeColor(selected[entry.value]) case final int value) entry.key: value,
      };
      _options['themeMode'] = dark ? '2' : '1';
      await _save('night', dark);
    } catch (error) {
      _report(error);
    }
  }
}
