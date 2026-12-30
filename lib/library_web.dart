import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:pdfx/pdfx.dart' show PdfDocument;
import 'package:quick_settings_with_flutter_plugins/quick_settings.dart';

import 'api.dart';
import 'diagnostics.dart';
import 'library_offline.dart';
import 'pdf_chapters.dart';
import 'photo.dart';
import 'reading_settings.dart' show chapterParagraphs;
import 'source_reader.dart';
import 'transfer_locks.dart';
import 'transfers.dart';
import 'web_file.dart' show savedWebFile;

Map _webEntry(Map row) => {...row}..remove('variable')..remove('downloadUrls')..remove('fromExplore');

Map webSource(Map row) {
  // Runtime sources use Dart Symbols. Imported JSON may also carry the
  // corresponding textual keys from an earlier client.
  final result = {...row}..removeWhere((key, _) => key is! String || key.startsWith('#'));
  for (final key in [
    'enabled',
    'enabledExplore',
    'enableJs',
    'loadWithBaseUrl',
    'singleUrl',
    'enabledCookieJar',
  ]) {
    if (row[key] is int) result[key] = row[key] == 1;
  }
  if (row['bookSourceUrl'] == null) return result;
  for (final key in ['ruleBookInfo', 'ruleContent', 'ruleExplore', 'ruleSearch', 'ruleToc', 'ruleReview']) {
    final value = row[key];
    if (value is String && value.trimLeft().startsWith('{')) result[key] = jsonDecode(value);
  }
  return result;
}

class LibraryWeb {
  LibraryWeb(this.db, this.directory, {this.wakeLock = false, TransferLocks? locks, this.openPdf = PdfDocument.openFile})
      : _locks = locks ?? TransferLocks();
  final Future<PdfDocument> Function(String) openPdf;
  final Library db;
  final Directory directory;
  final bool wakeLock;
  final TransferLocks _locks;
  final _active = <int>{};
  // Keep local revisions inside this service. Browser forms and downloaded
  // files use the author's publication time and carry no private version keys.
  final _sourceRevisions = <(bool, String), int>{};
  late final String token = _token();
  static String _token() {
    final random = Random.secure();
    return List.generate(8, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  late String address;
  bool _running = false;
  Future<void>? _closing;
  int _generation = 0;
  String? _stopReason;
  VoidCallback? expired;

  // Background transfers acquire their own locks in the foreground service.
  void foreground(bool visible) =>
      _locks.set(_running && wakeLock && visible ? TransferLock.cpuAndWifi : TransferLock.none);

  void timeout() {
    if (!_running) return;
    unawaited(_expire());
  }

  Future<void> _expire() async {
    try {
      await stop();
    } catch (error, stack) {
      diagnostics.record('关闭传书服务', error, stack);
    }
    // Let the panel offer a restart only after the listener ports are free.
    if (!_running) expired?.call();
  }

  Future<void> start(String address, int port, {bool visible = true}) async {
    if (_running) throw const FormatException('传书服务已开启');
    await _closing;
    _closing = null;
    final cache = await Directory('${directory.path}/uploads').create(recursive: true);
    await webService(token, 'start', [address, port, cache.path]);
    this.address = 'http://$address:$port/';
    _stopReason = null;
    _running = true;
    try {
      foreground(visible);
    } catch (_) {
      await stop();
      rethrow;
    }
    unawaited(_serve(++_generation));
  }

  Future<void> stop() => _closing ??= _stop();

  Future<void> _stop() async {
    _running = false;
    _active.clear();
    _sourceRevisions.clear();
    try {
      try {
        foreground(false);
      } finally {
        await webService(token, 'stop');
      }
    } finally {
      await setTransfer(this, null);
    }
  }

  Future<void> _serve(int generation) async {
    try {
      while (_running && _generation == generation) {
        final event = await webService(token, 'next');
        if (!_running || _generation != generation) break;
        if (event == false) {
          timeout();
          break;
        }
        if (event == null) continue;
        final int id = event[0];
        if (event.length == 1) {
          _active.remove(id);
          continue;
        }
        _active.add(id);
        unawaited(_request(id, event[1], event[2], event[3], event[4], event[5]));
      }
    } catch (error, stack) {
      if (!_running || _generation != generation) return;
      diagnostics.record('局域网 Web 服务', error, stack);
      _stopReason = '传书服务已中断，请重新开启';
      timeout();
    }
  }

  Future<void> _request(int id, String method, String path, Map fields, String body, String? file) async {
    bool live() => _running && _active.contains(id);
    Future<bool> send(int code, String data, {bool binary = false}) async {
      if (!live()) return false;
      return await webService(token, 'send', [id, code, data, binary]) == true;
    }

    Future<void> json(Map data) async {
      if (await send(200, 'application/json; charset=utf-8')) await send(0, jsonEncode(data));
    }

    try {
      if (method == 'WS') {
        final search = path == 'searchBook';
        try {
          final Map command = jsonDecode(body);
          final String term = command['key'] ?? '';
          if (path != 'rssSourceDebug' && term.trim().isEmpty) throw const FormatException('关键词不能为空');
          if (search) {
            final sources = (await db.allSources(
              false,
            )).where((s) => s['enabled'] == 1 && (s['searchUrl'] ?? '').isNotEmpty);
            for (final source in sources) {
              if (!live()) return;
              try {
                final rows = await onlineResults(source, source['searchUrl'], key: term);
                if (!await send(
                  0,
                  jsonEncode([
                    for (final r in rows) {..._webEntry(r), 'respondTime': source['respondTime']},
                  ]),
                )) {
                  return;
                }
              } on Exception {
                continue;
              }
            }
          } else {
            final rss = path == 'rssSourceDebug';
            final source = await db.source(rss, command['tag']);
            await for (final line in debugSource(source, rss, term)) {
              if (!live() || !await send(0, line)) return;
            }
          }
        } catch (e) {
          if (!search) await send(0, '$e');
        }
        await send(1000, search ? 'Search finish' : '调试结束');
        return;
      }
      Object? result;
      try {
        result = await handle(path, fields, body, file, live);
      } catch (error) {
        final message = error is FormatException ? error.message : '请求失败，请检查书籍、来源及网络';
        await json({'isSuccess': false, 'errorMsg': message});
        return;
      }
      if (result is Uint8List) {
        if (await send(200, 'application/octet-stream')) {
          for (var i = 0; i < result.length; i += 65536) {
            if (!await send(
              0,
              base64Encode(Uint8List.sublistView(result, i, min(i + 65536, result.length))),
              binary: true,
            )) {
              break;
            }
          }
        }
      } else {
        await json({'isSuccess': true, 'errorMsg': '', 'data': result ?? ''});
      }
    } finally {
      if (_active.remove(id)) await webService(token, 'send', [id, 0, null, false]);
    }
  }

  Future<Object?> handle(String path, Map fields, String body, String? file, bool Function() live) async {
    String field(String key) => (fields[key] as List?)?.firstOrNull ?? '';
    final url = field('url');
    final rss = path.contains('Rss');
    final config = File('${directory.path}/web-settings.json');
    final dynamic data = body.isEmpty ? null : jsonDecode(body);
    void guard() {
      if (!live()) throw const FormatException('连接已断开');
    }

    guard();
    switch (path) {
      case '/getBookshelf':
        return (await db.books()).map((row) {
          if (!PdfChapters.isPdf(row)) return _webEntry(row);
          return _webEntry(PdfChapters(row['totalChapterNum'], showTitle: db.showChapterTitle).book(row));
        }).toList();
      case '/getReadConfig':
        if (!await config.exists()) throw const FormatException('没有配置');
        return config.readAsString();
      case '/saveReadConfig':
        if (data == null) {
          if (await config.exists()) await config.delete();
          return '';
        }
        if (data is! Map || body.length > 65536) throw const FormatException('无效的阅读配置');
        final tmp = await File('${config.path}.${_token()}').writeAsString(body, flush: true);
        await tmp.rename(config.path);
        return '';
      case '/getBookSource' || '/getRssSource' || '/getBookSources' || '/getRssSources':
        final batch = path.endsWith('Sources');
        final rows = batch ? await db.allSources(rss) : [await db.source(rss, url)];
        final published = await db.publishedSources(rss ? 'rssSource' : 'bookSource', rows);
        final result = published.map(webSource).toList();
        guard();
        if (batch) _sourceRevisions.removeWhere((key, _) => key.$1 == rss);
        for (final row in rows) {
          final String key = row[rss ? 'sourceUrl' : 'bookSourceUrl'];
          _sourceRevisions[(rss, key)] = row['lastUpdateTime'];
        }
        return batch ? result : result.single;
      case '/saveBookSource' || '/saveRssSource' || '/saveBookSources' || '/saveRssSources':
        final batch = path.endsWith('Sources');
        final rows = batch ? (data as List).cast<Map>() : [data as Map];
        await db.importSources(rss, true, rows);
        return batch ? rows : '';
      case '/deleteBookSources' || '/deleteRssSources':
        final field = rss ? 'sourceUrl' : 'bookSourceUrl';
        final selected = <(int, Map)>[];
        final urls = <String>{};
        for (final row in data as List) {
          final key = row is Map ? row[field] : null;
          if (key is! String || !urls.add(key)) throw const FormatException('来源地址无效或重复');
          final revision = _sourceRevisions[(rss, key)];
          if (revision == null) throw const FormatException('来源已变更，请刷新');
          selected.add((revision, row));
        }
        guard();
        await db.removeWebSources(rss, selected);
        for (final (revision, row) in selected) {
          final key = (rss, row[field] as String);
          if (_sourceRevisions[key] == revision) _sourceRevisions.remove(key);
        }
        return '';
      case '/getReplaceRules':
        return jsonEncode(await db.replacements());
      case '/testReplaceRule':
        final rule = data['rule'];
        return db.previewRule(rule is String ? jsonDecode(rule) : rule, data['text']);
      case '/deleteReplaceRule' || '/saveReplaceRule':
        final original = (await db.replacements()).where((r) => r['id'] == data['id']).firstOrNull;
        guard();
        if (path == '/deleteReplaceRule') {
          if (original == null) throw const FormatException('规则已删除');
          await db.changeReplacements([data], null);
        } else {
          await db.saveReplacement(original, data);
        }
        return '';
      case '/getChapterList' || '/refreshToc' || '/getBookContent':
        final book = await db.book(url);
        if (book == null) throw const FormatException('未找到书籍');
        final local = book['origin'] == 'loc_book';
        // The catalog and downloaded chapters outlive a deleted book source.
        final source = local ? null : await db.findSource(false, book['origin']);
        if (savedWebFile(book) || source?['bookSourceType'] == 3) {
          throw const FormatException('请在客户端的书籍详情中选择要导入的文件');
        }
        var rows = !local && path == '/refreshToc' ? <Map>[] : await db.directory(book['bookUrl']);
        final refresh = path == '/refreshToc' || path == '/getChapterList' && rows.isEmpty;
        if (PdfChapters.isPdf(book)) {
          if (refresh) {
            final pages = await readPdf(db, url, (document) async => document.pagesCount, openPdf: openPdf);
            guard();
            await db.refreshPdf(book, rows.firstOrNull, pages);
            rows = await db.directory(url);
          }
          final pdf = PdfChapters(rows.length, showTitle: db.showChapterTitle);
          if (path != '/getBookContent') {
            return [
              for (final chapter in pdf.directory(rows))
                {..._webEntry(chapter), 'pdfHeadingLength': pdf.headingLength(chapter['index'])},
            ];
          }
          return chapterParagraphs(pdf.content(int.tryParse(field('index')) ?? -1), db.paragraphIndent);
        }
        if (local && canRefreshLocalToc(url) && refresh) {
          guard();
          await db.refreshText(book, rows.firstOrNull);
          rows = await db.directory(url);
        }
        if (!local && rows.isEmpty && path != '/getBookContent') {
          if (source == null) throw const FormatException('未找到对应书源,请换源');
          // Web requests use the saved rules without the app's private login session.
          await updateOnlineDirectory(db, book, source: source, guard: guard);
          rows = await db.directory(book['bookUrl']);
        }
        if (path != '/getBookContent') return rows.map(_webEntry).toList();
        final index = rows.indexWhere((r) => r['index'] == int.tryParse(field('index')));
        if (index < 0) throw const FormatException('未找到章节');
        final body = await chapterText(db, book, source, rows, index, hideTitle: true);
        return chapterParagraphs(body, db.paragraphIndent);
      case '/saveBookProgress':
        final book = await db.named(data['name'], data['author']);
        if (book == null) throw const FormatException('未找到书籍');
        final rows = await db.directory(book['bookUrl']);
        final index = data['durChapterIndex'], position = data['durChapterPos'];
        if (index is! int || position is! int || position < 0) throw const FormatException('阅读进度无效');
        final pdf = PdfChapters.isPdf(book) ? PdfChapters(rows.length, showTitle: db.showChapterTitle) : null;
        final target = pdf?.pageOf(index, position) ?? index;
        final row = rows.where((r) => r['index'] == target).firstOrNull;
        if (row == null || (pdf?.title(index) ?? row['title']) != data['durChapterTitle']) {
          throw const FormatException('目录已变更，请刷新');
        }
        final int time = data['durChapterTime'];
        if (time > DateTime.now().millisecondsSinceEpoch + 300000) throw const FormatException('请检查设备时间');
        guard();
        await db.progress(book, row, pdf == null ? position : 0, time);
        return '';
      case '/saveBook':
        final source = await db.source(false, data['origin']);
        if (source['enabled'] != 1) throw const FormatException('书源已停用');
        final details = await onlineDetails(source, _webEntry(data));
        final rows = await shelfDirectory(source, details);
        guard();
        await db.onlineBook(details, rows, source['lastUpdateTime']);
        return '';
      case '/deleteBook':
        await db.removeBook(data);
        return '';
      case '/addLocalBook':
        if (file == null) throw const FormatException('fileData 不能为空');
        await importPrivateBook(db, directory, field('fileName'), (path) async {
          await File(file).copy(path);
          guard();
        });
        return true;
      case '/cover' || '/image':
        final image = field('path');
        final book = await db.book(url.isEmpty ? image : url);
        final link = path == '/cover' && book != null ? bookCoverPath(book) ?? '' : image;
        if (path == '/cover' && link == 'use_default_cover') {
          return Uint8List.sublistView(await rootBundle.load('assets/image_cover_default.jpg'));
        }
        if (book != null && PdfChapters.isPdf(book)) {
          if (path == '/image') {
            final page = int.tryParse(image, radix: 10) ?? -1;
            return pdfPageImage(db, book['bookUrl'], page, int.tryParse(field('width')) ?? 640, openPdf: openPdf);
          }
          if (link.isEmpty) return pdfPageImage(db, book['bookUrl'], 0, 84, openPdf: openPdf);
        }
        if (path == '/cover' &&
            book != null &&
            book['origin'] == 'loc_book' &&
            link.isEmpty &&
            book['bookUrl'].endsWith('.epub')) {
          return epubCover(db, book['bookUrl']);
        }
        if (path == '/cover' &&
            book != null &&
            link.startsWith('data:image/png;base64,') &&
            link.length < 2 << 20) {
          return Uri.parse(link).data!.contentAsBytes();
        }
        sourceUri(link);
        if (path == '/cover' && !await canLoadCover(db.coverOnlyWifi)) throw const FormatException('仅在 WiFi 下加载网络封面');
        return sourceImage(link, const {});
      default:
        throw const FormatException('未知的网页请求');
    }
  }
}

class _PairCode extends CustomPainter {
  _PairCode(this.address) : pixels = qrPixels(address);
  final String address;
  final Uint8List pixels;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    final scale = size.width / 256;
    canvas.scale(scale, scale);
    for (var y = 0; y < 240; y++) {
      var x = 0;
      while (x < 240) {
        if (pixels[y * 240 + x] != 0) {
          x++;
          continue;
        }
        final first = x;
        while (x < 240 && pixels[y * 240 + x] == 0) {
          x++;
        }
        canvas.drawRect(Rect.fromLTRB(first + 8.0, y + 8.0, x + 8.0, y + 9.0), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PairCode oldDelegate) => oldDelegate.address != address;
}

const webPanelRoute = '/lan-transfer';

@pragma('vm:entry-point')
Tile _openTransfer(Tile tile) {
  FlutterForegroundTask.launchApp(webPanelRoute);
  return tile;
}

class WebPanel extends StatefulWidget {
  const WebPanel({
    super.key,
    required this.db,
    required this.directory,
    required this.running,
    required this.onKeep,
    required this.port,
    required this.savePort,
    this.wakeLock = false,
  });
  final int port;
  final bool wakeLock;
  final ValueChanged<int> savePort;
  final LibraryWeb? running;
  final ValueChanged<LibraryWeb?> onKeep;
  final Library db;
  final Directory directory;
  @override
  State<WebPanel> createState() => _WebPanelState();
}

class _WebPanelState extends State<WebPanel> with WidgetsBindingObserver {
  late LibraryWeb? _service = widget.running;
  late bool _keep = widget.running != null;
  String? get _address => _service?.address;
  String? _error;
  bool _busy = false;
  late String _port = widget.port.toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service?.expired = _expired;
  }

  bool get _visible => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.detached || AppLifecycleState.hidden || AppLifecycleState.paused => false,
    _ => true,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_keep || !mounted) return;
    try {
      _service?.foreground(_visible);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _expired() {
    if (mounted) {
      widget.onKeep(null);
      setState(() {
        _keep = false;
        _error = _service?._stopReason ?? '后台传输超时，服务已关闭';
        _service = null;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_keep) {
      final clear = widget.onKeep;
      _service?.expired = () => clear(null);
    } else {
      unawaited(_service?.stop().catchError((Object error, StackTrace stack) =>
          diagnostics.record('关闭传书服务', error, stack)));
    }
    super.dispose();
  }

  Future<void> _tile() async {
    try {
      QuickSettings.setup(onTileClicked: _openTransfer);
      final result = await QuickSettings.addTileToQuickSettings(
        label: '趣读传书',
        drawableName: 'ic_launcher_funread_mono',
      ).timeout(const Duration(seconds: 3), onTimeout: () => null);
      if (result?.success == false) throw const FormatException('无法添加传书快捷入口');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('如未弹出添加窗口，请在系统快捷设置中编辑并添加趣读传书')));
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _background(bool value) async {
    final service = _service!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!value) {
        try {
          await setTransfer(service, null);
        } finally {
          // Transfers removes an owner even when the service notification
          // cannot be updated. The visible panel must take the locks back.
          if (mounted && _service == service) {
            _keep = false;
            widget.onKeep(null);
            service.foreground(_visible);
          }
        }
        return;
      }
      await setTransfer(service, '局域网 Web 服务', onTimeout: service.timeout,
          webToken: service.token, wakeLock: service.wakeLock);
      if (!mounted || _service != service) {
        await service.stop();
        return;
      }
      _keep = true;
      widget.onKeep(service);
      service.foreground(false);
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_service != null) {
        if (_keep) widget.onKeep(null);
        _keep = false;
        final service = _service!;
        _service = null;
        service.expired = null;
        await service.stop();
      } else {
        final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        final ip = interfaces
            .expand((i) => i.addresses)
            .map((ip) => ip.address)
            .where((ip) => RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)').hasMatch(ip))
            .firstOrNull;
        if (ip == null) throw const FormatException('请先连接可信的局域网');
        final service = LibraryWeb(widget.db, widget.directory, wakeLock: widget.wakeLock);
        final port = int.parse(_port);
        if (!mounted) return;
        await service.start(ip, port, visible: _visible);
        if (!mounted) {
          await service.stop();
          return;
        }
        if (!service._running) throw FormatException(service._stopReason ?? '传书服务未能启动');
        service.expired = _expired;
        _service = service;
        widget.savePort(port);
      }
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('局域网 Web 服务'),
        actions: [
          if (Platform.isAndroid)
            IconButton(tooltip: '添加传书快捷入口', onPressed: _tile, icon: const Icon(Icons.dashboard_customize)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('仅在可信网络开启。使用 HTTP 明文传输，持连接码的设备可以读写书架、阅读进度和来源（包括来源内的请求头与脚本）。默认退出此页自动关闭。'),
          if (_service == null)
            TextFormField(
              initialValue: _port,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '端口（1024–65530）'),
              onChanged: (value) => _port = value,
            ),
          if (_service != null) ...[
            SwitchListTile(
              title: const Text('离开此页后继续运行'),
              subtitle: Text(_keep ? '后台传输已开启，可从“我的”返回管理。' : '本次有效。可从“我的”返回管理。'),
              value: _keep,
              onChanged: _busy ? null : _background,
            ),
            Center(
              child: Semantics(
                image: true,
                label: '局域网配对二维码',
                child: CustomPaint(
                  size: const Size.square(256),
                  painter: _PairCode('$_address?pair=${_service!.token}'),
                ),
              ),
            ),
            SelectableText('在电脑浏览器中打开 $_address\n连接码 ${_service!.token}'),
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('复制带连接码的链接'),
              onPressed: () => Clipboard.setData(ClipboardData(text: '$_address?pair=${_service!.token}')),
            ),
          ],
          if (_error != null) SelectableText(_error!),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _toggle, child: Text(_service == null ? '开启服务' : '关闭服务')),
        ],
      ),
    ),
  );
}
