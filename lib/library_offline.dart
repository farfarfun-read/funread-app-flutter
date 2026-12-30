import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List, rootBundle;
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'book_search.dart';
import 'diagnostics.dart';
import 'export_files.dart';
import 'export_section.dart';
import 'file_manager.dart' show exportColors, pickExportDirectory;
import 'library_backup.dart' show Dav, savedExportDav;
import 'logs.dart' show DiagnosticLog;
import 'pdf_chapters.dart';
import 'reading_settings.dart' show ReadingText;
import 'source_reader.dart';
import 'transfers.dart';

export 'book_search.dart' show BookMatches;

part 'cache.dart';

const bookExtensions = ['txt', 'md', 'epub', 'umd', 'mobi', 'azw', 'azw3', 'pdf'];
const archiveExtensions = ['zip', 'rar', '7z'];

bool canRefreshLocalToc(String url) {
  final filename = url.toLowerCase();
  return bookExtensions.any((ext) => ext != 'pdf' && filename.endsWith('.$ext'));
}

Future<void> updateOnlineDirectory(Library db, Map book, {Map? source, VoidCallback? guard, bool auto = false}) async {
  final current = source ?? await db.runtimeSource(await db.source(false, book['origin']));
  guard?.call();
  final initial = book['totalChapterNum'] == 0 && book['tocUrl'] == '';
  final previousVariable = book['variable'] ?? '';
  final details = await prepareDirectory(current, book, onSourceVariable: (value) => current[#variable] = value);
  guard?.call();
  final chapters = await onlineDirectory(current, details);
  guard?.call();
  // A shelf import may only have a search result. Match the saved identity
  // even if the details rule normally renames search results.
  await db.onlineBook(initial ? {
    ...details, 'name': book['name'], 'author': book['author'], 'initialVariable': previousVariable,
  } : details, chapters, current['lastUpdateTime'], previous: book['lastCheckTime'], auto: auto);
}

// A restored book may have no directory yet. Keep failures inside the reader so it can offer 换源.
Future<Map> openReader(Library db, String mode, String url, {
  int? active, Future<String?> Function(Map)? recover, Future<PdfDocument> Function(String) openPdf = PdfDocument.openFile,
}) async {
  final state = await db.reader(mode, url, active: active);
  final Map book = state['book'];
  if (book['origin'] == 'loc_book') {
    final String path = book['bookUrl'];
    if (mode == 'text' && PdfChapters.isPdf(book)) {
      final count = await readPdf(db, path, (document) async => document.pagesCount, openPdf: openPdf);
      final modified = (await File(path).lastModified()).millisecondsSinceEpoch;
      if (count == state['count'] && modified <= (book['latestChapterTime'] ?? 0)) return state;
      await db.refreshPdf(book, state['chapter'], count);
      return db.reader(mode, path);
    }
    if (mode != 'text' || !canRefreshLocalToc(path)) return state;
    if (state['count'] == 0) {
      await db.refreshText(book, null);
    } else {
      final saved = book['latestChapterTime'];
      if (saved is! int) return state;
      final file = await privateBookFile(Directory(db.directoryPath), path);
      if (file == null || (await file.lastModified()).millisecondsSinceEpoch <= saved ||
          await db.hasChapterEdits(path)) {
        return state;
      }
      await db.refreshText(book, state['chapter']);
    }
    return db.reader(mode, path, active: active);
  }
  if (state['source'] == null && recover != null) {
    final next = await recover(state['book']);
    if (next != null) return db.reader(mode, next);
  }
  if (state['count'] != 0) return state;
  await updateOnlineDirectory(db, state['book']);
  return db.reader(mode, url, active: active);
}

// A restored shelf can refer to files outside this installation.
Future<File?> privateBookFile(Directory directory, String path) async {
  final file = File(path);
  if (file.parent.parent.path != '${directory.path}/books' ||
      !bookExtensions.any((ext) => path.endsWith('/book.$ext')) ||
      !await file.exists()) {
    return null;
  }
  // Android can expose the app root under a different path. Require every
  // component below it, including databases/books, to remain unchanged.
  final app = directory.parent;
  final expected = '${await app.resolveSymbolicLinks()}${path.substring(app.path.length)}';
  if (await file.resolveSymbolicLinks() != expected) return null;
  return file;
}

Future<T> readPdf<T>(
  Library db, String url, Future<T> Function(PdfDocument) action, {
  Future<PdfDocument> Function(String) openPdf = PdfDocument.openFile,
}) async {
  final file = await privateBookFile(Directory(db.directoryPath), url);
  if (file == null) throw const FormatException('文件不在本地书库中');
  final document = await openPdf(file.path);
  try {
    return await action(document);
  } finally {
    await document.close();
  }
}

Future<T> readPdfPage<T>(PdfDocument document, int index, FutureOr<T> Function(PdfPage) action) async {
  if (index < 0 || index >= document.pagesCount) throw const FormatException('PDF 页码无效');
  final page = await document.getPage(index + 1);
  try {
    if (!page.width.isFinite || page.width <= 0 || !page.height.isFinite || page.height <= 0) {
      throw const FormatException('PDF 页面尺寸无效');
    }
    return await action(page);
  } finally {
    await page.close();
  }
}

Future<Uint8List> pdfPageImage(
  Library db, String url, int index, int width, {
  Future<PdfDocument> Function(String) openPdf = PdfDocument.openFile,
}) => readPdf(db, url, (document) => readPdfPage(document, index, (page) async {
    final scale = min(width.clamp(1, 4096) / page.width, 4096 / page.height);
    final image = await page.render(
      width: max(1, page.width * scale), height: max(1, page.height * scale), backgroundColor: '#FFFFFF',
    );
    if (image == null) throw const FormatException('PDF 页面生成失败');
    return image.bytes;
}), openPdf: openPdf);

Future<String> importPrivateBook(
  Library db,
  Directory directory,
  String name,
  Future<void> Function(String) save, {
  Map? previous,
  String? charset,
  String? archiveName,
  Map? webFile,
  bool redownload = false,
  Map<int, String> groups = const {},
}) async {
  if (redownload && (previous?['originName'] != name || previous?['lastCheckTime'] is! int)) {
    throw const FormatException('书籍已变更，请刷新后重试');
  }
  final ext = name.split('.').last.toLowerCase();
  if (!name.contains('.') ||
      name.contains(RegExp(r'[/\\\x00]')) ||
      name.length > 512 ||
      !bookExtensions.contains(ext)) {
    throw const FormatException('文件名或电子书类型无效');
  }
  final parent = await Directory('${directory.path}/books').create(recursive: true);
  final stage = await parent.createTemp();
  final path = '${stage.path}/book.$ext';
  try {
    await save(path);
    int? pages;
    if (ext == 'pdf') {
      final document = await PdfDocument.openFile(path);
      try {
        pages = document.pagesCount;
      } finally {
        await document.close();
      }
    }
    return await db.importLocal(path, name, pages: pages, previous: previous, archiveName: archiveName,
        webFile: webFile,
        remoteRevision: redownload ? previous!['lastCheckTime'] : null,
        charset: ext == 'txt' || ext == 'md' ? charset : null, groups: groups);
  } catch (_) {
    // A lost reply may follow a successful commit. Never discard a published private copy.
    if (await db.book(path) == null) await stage.delete(recursive: true);
    rethrow;
  }
}

Future<String> chapterText(
  Library db,
  Map book,
  Map? source,
  List<Map> chapters,
  int index, {
  bool hideTitle = false,
}) async {
  final text = (await chapterSource(db, book, source, chapters, index, background: true)).text;
  final result = await db.filteredChapter(book, chapters[index], text);
  return (await ReadingText.fromChapter(result, {'converter': db.chineseConverter},
      reveal: !hideTitle, format: false)).text;
}

Future<ChapterContent> chapterSource(
  Library db,
  Map book,
  Map? source,
  List<Map> chapters,
  int index, {
  ChapterRefresh? refresh,
  bool prefetch = false,
  bool background = false,
  bool Function()? live,
}) async {
  final row = chapters[index];
  if (book['origin'] == 'loc_book') return ChapterContent(await db.localChapter(row));
  if (virtualVolume(row)) return ChapterContent(row['tag'] ?? '');
  if (refresh == null) {
    final cached = await db.cachedChapter(row);
    if (cached != null) return cached;
  }
  if (source == null) throw const FormatException('未找到当前书源');
  final range = refresh == ChapterRefresh.after || refresh == ChapterRefresh.all;
  if (range && _Download.active.containsKey((db, book['bookUrl']))) throw const FormatException('本书正在下载');
  final String next = chapters[(index + 1) % chapters.length]['url'];
  if (live != null && !live()) return const ChapterContent('');
  var body = await onlineChapterPage(source, row, next, book: book);
  if (live != null && !live()) return const ChapterContent('');
  if (range && _Download.active.containsKey((db, book['bookUrl']))) throw const FormatException('本书正在下载');
  if (body.text.trim().isEmpty && body.images.isEmpty && row['isVolume'] == 1) return body;
  final changes = _chapterChanges(body.changes, background);
  if (changes != body.changes) body = ChapterContent(body.text, body.images, body.anchors, changes);
  if (prefetch) {
    if (!await db.prefetchText(source, row, body)) return body;
  } else {
    await db.cacheText(source, row, body, refresh: refresh);
  }
  if (changes != null) await _applyChapterChanges(db, book, row, changes);
  return body;
}

Map<String, String?>? _chapterChanges(Map<String, String?>? changes, bool background) {
  if (!background || changes?['bookVariable'] == null) return changes;
  if (changes!['title'] == changes['previousTitle'] && changes['variable'] == changes['previousVariable']) return null;
  return {...changes}..remove('previousBookVariable')..remove('bookVariable');
}

Future<void> _applyChapterChanges(Library db, Map book, Map row, Map<String, String?> changes) async {
  var title = changes['title']!;
  if (title != changes['previousTitle']) {
    // An explicit rename takes precedence over a replacement title from the source.
    final current = await db.chapterRow(row['bookUrl'], row['index']);
    if (current == null || current['url'] != row['url'] || current['variable'] != changes['variable']) return;
    title = current['title'];
  }
  final renamed = title != changes['previousTitle'];
  final display = <String, dynamic>{'title': title};
  if (renamed && row.containsKey('rawTitle')) await db.displayTitles(book, [display]);
  // Only update the snapshots used by this request. The database is authoritative.
  if ((row['rawTitle'] ?? row['title']) == changes['previousTitle'] && row['variable'] == changes['previousVariable']) {
    if (renamed) {
      row..remove('convertedTitle')..addAll(display);
      if (book['durChapterIndex'] == row['index']) book['durChapterTitle'] = title;
      if (book['totalChapterNum'] == row['index'] + 1) book['latestChapterTitle'] = title;
    }
    if (changes['variable'] != changes['previousVariable']) row['variable'] = changes['variable'];
  }
  if (changes['bookVariable'] != null && book['variable'] == changes['previousBookVariable']) {
    book['variable'] = changes['bookVariable'];
  }
}

Future<List<String>> chapterMedia(
  Library db, Map book, Map source, Map row, {
  required bool audio,
  required bool Function() live,
  String? nextChapter,
  bool background = false,
  Set<String>? resolvedMedia,
}) async {
  Map<String, String?>? result;
  var resolved = false;
  final links = await onlineMedia(source, row, audio: audio, book: book, nextChapter: nextChapter,
      onChanges: (values) => result = values, onResolved: () => resolved = true);
  final changes = _chapterChanges(result, background);
  if (changes != null && live()) {
    await db.mediaChapter(source, row, changes);
    await _applyChapterChanges(db, book, row, changes);
  }
  // Android records chapters parsed with a content rule, but not direct
  // media links. Keep only the chapter key, not the resolved playback URL.
  if (resolved && resolvedMedia != null && live()) resolvedMedia.add(row['url']);
  return links;
}

Future<void> prefetchChapters(
  Library db, Map book, Map? source, List<Map> chapters, int current, int count, bool Function() live,
) async {
  if (source == null || book['origin'] == 'loc_book' || count <= 0) return;
  bool ready() => live() && !_Download.active.containsKey((db, book['bookUrl']));
  var failures = 0;
  for (final step in [1, -1]) {
    final limit = step == 1 ? count : min(count, 5);
    for (var distance = 1; distance <= limit; distance++) {
      final i = current + step * distance;
      if (i < 0 || i >= chapters.length) break;
      if (!ready()) return;
      final row = chapters[i];
      if (row['isVolume'] == 1 || row['isVip'] == 1 || row['isPay'] == 1) continue;
      try {
        await chapterSource(db, book, source, chapters, i, prefetch: true, live: ready);
      } catch (_) {
        // A failed speculative read must not interrupt the open chapter.
        if (++failures >= 3) return;
      }
    }
  }
}

String _uuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return [
    for (var i = 0; i < 16; i++)
      '${[4, 6, 8, 10].contains(i) ? '-' : ''}${bytes[i].toRadixString(16).padLeft(2, '0')}',
  ].join();
}

class _Download extends ChangeNotifier {
  _Download(this.db, this.book, this.chapters, this.cached, this.first, this.last) : at = first;

  static final active = <(Library, String), _Download>{};
  final Library db;
  final Map book;
  final List<Map> chapters;
  final Set<int> cached;
  final int first, last;
  final failed = <int, String>{};
  int at;
  bool foregroundOnly = false, timedOut = false, completed = false;
  void Function()? abort;
  (Library, String) get key => (db, book['bookUrl'] as String);
  bool get live => active[key] == this;

  void stop() {
    if (!live) return;
    active.remove(key);
    unawaited(setTransfer(this, null).catchError((Object error) => debugPrint('停止下载通知失败  $error')));
    abort?.call();
    notifyListeners();
  }

  Future<void> run(bool refresh, {Set<int>? selection, bool illustrations = true}) async {
    active[key] = this;
    final media = (book['type'] as int) & 96 != 0;
    var hasMedia = media;
    Map? source;
    try {
      try {
        await setTransfer(this, '离线下载', onTimeout: () {
          if (!live) return;
          timedOut = true;
          failed[at.clamp(first, last)] = '后台传输已超时，请重新开始下载';
          stop();
        });
      } catch (_) {
        // Foreground-only downloads still work when notifications are denied.
        foregroundOnly = true;
        if (live) notifyListeners();
      }
      if (!live) return;
      if (selection == null) await db.saveDownloadRange(key.$2, chapters[first]['url'], chapters[last]['url']);
      if (illustrations && !media && !refresh) {
        final pictures = await db.pictureChapters(key.$2);
        if (pictures.isNotEmpty) {
          pictures.removeAll((await savedMedia(db, key.$2)).keys);
          cached.removeAll(pictures);
        }
      }
      for (var i = first; live && i <= last; i++) {
        final row = chapters[i];
        if (selection != null && !selection.contains(i)) continue;
        if (virtualVolume(row) || (!refresh && cached.contains(row['index']))) continue;
        try {
          source ??= await db.runtimeSource(await db.source(false, book['origin']));
          if (!live) return;
          if (media) {
            await cacheMediaChapter(
              db,
              source,
              row,
              book: book,
              nextChapter: chapters[(i + 1) % chapters.length]['url'],
              audio: (book['type'] as int) & 32 != 0,
              live: () => live,
              cancel: (f) => abort = f,
            );
          } else {
            final page = await chapterSource(db, book, source, chapters, i,
                refresh: refresh ? ChapterRefresh.current : null, background: true, live: () => live);
            if (illustrations && page.images.isNotEmpty && live) {
              hasMedia = true;
              await cacheMediaChapter(db, source, row, book: book, audio: false, page: page,
                  live: () => live, cancel: (f) => abort = f);
            }
          }
          if (!live) return;
          cached.add(row['index']);
        } catch (error) {
          if (!live) return;
          failed[i] = '$error';
        } finally {
          abort = null;
        }
        at = i + 1;
        notifyListeners();
      }
      if (hasMedia && live) await cleanMedia(db);
      completed = live;
    } catch (error) {
      if (live) failed[last] = '$error';
    } finally {
      stop();
    }
  }
}

Future<void> downloadChapters(Library db, Map book, List<Map> chapters, int first, int last,
    ValueChanged<String> report) async {
  if (first < 1 || last < first || last > chapters.length) throw const FormatException('请选择有效的章节范围');
  final cached = await db.cachedPages(book['bookUrl']);
  final task = _Download(db, book, chapters, cached, first - 1, last - 1);
  if (_Download.active.containsKey(task.key)) throw const FormatException('本书正在下载');
  unawaited(task.run(false).then((_) {
    if (task.failed.isNotEmpty) {
      report('下载失败 ${task.failed.length} 章，${task.failed.values.first}');
    } else if (task.completed) {
      report('离线缓存完成');
    }
  }));
}

void stopDownloads(Library db) {
  for (final task in _Download.active.values.where((task) => task.db == db).toList()) {
    task.stop();
  }
}

Future<Dav?> _confirmUpload(BuildContext context, int count, String format) async {
  final dav = await savedExportDav();
  try {
    if (context.mounted && await showDialog<bool>(
      context: context, builder: (dialog) => AlertDialog(
        title: Text('上传 $count 本 $format 到 WebDAV？'),
        content: Text('将下载缺失的章节并上传到 ${dav.root.resolve("books/")}。同名文件不会覆盖。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('上传')),
        ],
      ),
    ) == true && context.mounted) {
      return dav;
    }
  } catch (_) {
    dav.close();
    rethrow;
  }
  dav.close();
  return null;
}

Future<Uri?> _exportFolder(BuildContext context, Library db, Future<void> Function(String, Object)? save,
    {bool change = false}) async {
  final previous = db.exportBookPath;
  if (!change && previous != null) return previous;
  final folder = (await pickExportDirectory(context, exportColors(context),
      title: context.label('export_folder', '导出文件夹'), previous: previous))?.$1;
  if (folder == null || !context.mounted) return null;
  final persistent = await retainBookExportFolder(folder);
  if (!context.mounted) return null;
  await save?.call('exportBookPath', persistent ? folder.toString() : '');
  db.exportBookPath = folder;
  return folder;
}

Future<Uint8List> _assetBytes(String name) async => Uint8List.sublistView(await rootBundle.load(name));

const _epub = 'android/app/src/main/assets/epub';
final _epubAssets = Future.wait([
  for (final (file, path, title) in [
    ('chapter.html', 'Text/chapter.html', ''),
    ('fonts.css', 'Styles/fonts.css', ''),
    ('main.css', 'Styles/main.css', ''),
    ('logo.png', 'Images/logo.png', ''),
    ('cover.html', 'Text/cover.html', 'img_cover'),
    ('intro.html', 'Text/intro.html', 'book_intro'),
  ]) _assetBytes('$_epub/$file').then((bytes) => [path, base64Encode(bytes), title]),
]);

Future<XFile> exportBook(Library db, Map book, List<Map> chapters, bool epub, {
  int? volume, Future<Uint8List>? Function(Map)? loadCover, List<List<String>>? assets,
}) async {
  Uint8List? cover;
  final labels = db.exportLabels;
  if (epub) {
    try {
      cover = await loadCover?.call(book);
    } on Exception {
      // A broken or offline cover should not prevent exporting the cached chapters.
    }
    cover ??= await _assetBytes('assets/image_cover_default.jpg');
    assets ??= [
      for (final entry in await _epubAssets)
        if (entry[2].isEmpty) entry else [entry[0], entry[1], labels[entry[2]] ?? (entry[2] == 'img_cover' ? '封面' : '内容简介')],
    ];
  }
  return XFile(await db.exportText(book, chapters, epub, _uuid(), volume: volume,
      assets: assets, cover: cover,
      textLayout: epub ? null : [db.paragraphIndent, labels['author_show'] ?? '作者：%s', labels['intro_show'] ?? '简介：%s']));
}

Future<List<List<int>>?> _chooseEpub(BuildContext context, Library db, Map book, int count,
    Future<void> Function(String, Object)? save) {
  final colors = exportColors(context);
  final example = context.label('result_analyzed', '解析示例');
  Future<String?> evaluate(String script) => exportFilenameRule(
      book['name'], bookAuthor(book['author']), script, volume: 1);
  return showDialog<List<List<int>>>(
    context: context, barrierColor: const Color(0x99000000),
    builder: (dialog) => Dialog(
      // Resize before the focused field scrolls into view on keyboard changes.
      insetAnimationDuration: Duration.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(width: 480, height: 444, child: ExportSectionPanel(
        config: {
          ...colors, 'background': colors['dialog'] ?? colors['background'],
          'secondary': colors['secondary'] ?? colors['text'],
          'checkFill': colors['dialog'] ?? colors['background'],
          'checkBorder': colors['secondary'] ?? colors['text'],
          'filename': db.episodeExportFileName,
          'labels': {
            'title': context.label('select_section_export', '选择待导出章节'),
            'all': context.label('export_all', '导出所有'), 'custom': context.label('custom_export', '自定义导出'),
            'filename': context.label('export_file_name', '导出文件名'),
            'size': context.label('file_contains_number', '每个文件包含的章节数量'),
            'scope': context.label('export_chapter_index', '需要输出的章节'),
            'error': context.label('error_scope_input', '请输入正确的范围'),
            'ok': context.label('ok', '确定'), 'cancel': context.label('dialog_cancel', '取消'),
          },
        },
        preview: (script) async {
          final name = await evaluate(script);
          if (name == null || name.contains(RegExp(r'[\x00-\x1f\x7f]'))) return 'Error';
          final filename = "${name.replaceAll(RegExp(r'[\x22*/:<>?\\|]'), '_')}.epub";
          return utf8.encode(filename).length > 255 ? 'Error' : '$example: $filename';
        },
        save: (script) async {
          if (await evaluate(script) == null || !context.mounted) return;
          if (save == null) {
            db.episodeExportFileName = script;
          } else {
            await save('episodeExportFileName', script);
          }
        },
        export: (scope, size) async {
          try {
            final plan = scope == null ? <List<int>>[] : await db.epubPlan(scope, count, size);
            if (dialog.mounted) Navigator.pop(dialog, plan);
            return true;
          } on FormatException {
            return false;
          }
        },
        cancel: () => Navigator.pop(dialog),
      )),
    ),
  );
}

Future<List<XFile>> _exportVolumes(Library db, Map book, List<Map> chapters, bool epub, {
  List<List<int>>? volumes, Future<Uint8List>? Function(Map)? loadCover, required bool Function() stopped,
  void Function(double)? progress, List<List<String>>? assets,
}) async {
  final files = <XFile>[];
  final names = <String>{};
  for (var i = 0; i < (volumes?.length ?? 1); i++) {
    if (stopped()) return [];
    final entries = volumes == null ? chapters : [for (final index in volumes[i]) chapters[index]];
    final file = await exportBook(db, book, entries, epub, volume: volumes == null ? null : i + 1,
        loadCover: loadCover, assets: assets);
    if (stopped()) return [];
    if (!names.add(file.name)) throw const FormatException('分卷文件重名，请在文件名中加入 epubIndex');
    files.add(file);
    if (volumes != null) progress?.call(files.length / volumes.length);
  }
  return files;
}

class OfflineBook extends StatefulWidget {
  const OfflineBook({super.key, required this.library, required this.book, this.onMatches, this.query = '',
    this.previous, this.style = const {}, this.current, this.ink = false, this.loadCover, this.save});
  final Future<void> Function(String, Object)? save;
  final Future<Uint8List>? Function(Map)? loadCover;
  final ValueChanged<BookMatches>? onMatches;
  final String query;
  final BookMatches? previous;
  final Map style;
  final int? current;
  final bool ink;
  final Library library;
  final Map book;
  @override
  State<OfflineBook> createState() => _OfflineBookState();
}

class _OfflineBookState extends State<OfflineBook> {
  Library get db => widget.library;
  String get url => widget.book['bookUrl'];
  bool get media => (widget.book['type'] as int) & 96 != 0;
  bool get _readerSearch => !media && widget.onMatches != null;
  _Download? _task;
  Dav? _upload;
  bool get local => widget.book['origin'] == 'loc_book';
  List<Map> _chapters = [];
  Set<int> _cached = {};
  String? _error;
  bool _busy = false, _resume = false;
  int _request = 0, _first = 0, _last = 0, _at = 0;
  final _matches = BookHits();
  late bool _useReplace = widget.previous?.useReplace ?? false;
  int? _selected;
  final _scroll = ScrollController();
  double _resultExtent = 100;
  String _query = '';
  Map<int, String> _failed = {};
  Map<int, String> _downloadFailures = const {};
  late final _search = TextEditingController(text: widget.query);
  final _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request++;
    _upload?.close();
    _task?.removeListener(_changed);
    _scroll.dispose();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _attach(_Download task) {
    _task = task;
    _cached = task.cached;
    if (_readerSearch) {
      _downloadFailures = task.failed;
    } else {
      _chapters = task.chapters;
      _failed = task.failed;
      _first = task.first;
      _last = task.last;
      _at = task.at;
      _busy = true;
    }
    task.addListener(_changed);
  }

  void _changed() {
    final task = _task!;
    setState(() {
      if (!_readerSearch) _at = task.at;
      if (!task.live) {
        task.removeListener(_changed);
        _task = null;
        if (!_readerSearch) _busy = false;
      }
    });
  }

  Future<void> _load() async {
    final task = _Download.active[(db, url)];
    if (task != null && !_readerSearch) {
      _attach(task);
      return;
    }
    try {
      final entries = _readerSearch
          ? await db.readingDirectory(widget.book, converter: widget.style['converter'] ?? 0)
          : await db.directory(url);
      final cached = local
          ? <int>{}
          : media
          ? (await savedMedia(db, url)).keys.toSet()
          : await db.cachedPages(url);
      final range = local || _readerSearch ? null : await db.downloadRange(url);
      if (!mounted) return;
      if (entries.isEmpty) throw const FormatException('目录为空');
      setState(() {
        _chapters = entries;
        _last = entries.length - 1;
        _cached = cached;
        final active = _Download.active[(db, url)];
        if (_readerSearch && active != null) _attach(active);
        if (range case [String start, String end]) {
          final first = entries.indexWhere((row) => row['url'] == start);
          final last = entries.indexWhere((row) => row['url'] == end);
          if (first >= 0 && last >= first && Iterable.generate(last - first + 1, (i) => i + first).any((i) => !_available(i))) {
            _first = first;
            _last = last;
            _resume = true;
          }
        }
      });
      if (!media && widget.query.isNotEmpty) {
        final previous = widget.previous;
        if (previous != null && previous.query == widget.query &&
            previous.hits.everyChapter((index, url) =>
                index < entries.length && entries[index]['url'] == url && _available(index))) {
          _query = previous.query;
          _matches.addAll(previous.hits);
          _selected = previous.selected;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients && _selected != null) {
              _scroll.jumpTo((_selected! * _resultExtent).clamp(0.0, _scroll.position.maxScrollExtent));
            }
          });
        } else {
          await _run('搜索');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  bool _available(int i) => local || virtualVolume(_chapters[i]) || _cached.contains(_chapters[i]['index']);

  void _cancel() {
    _request++;
    _upload?.close();
    if (!_readerSearch) _task?.stop();
    setState(() => _busy = false);
  }

  void _select(int result, Map row, int offset) {
    if (_matches.isNotEmpty) {
      if (_busy) _cancel();
      widget.onMatches?.call(BookMatches(_query, BookHits()..addAll(_matches), result, _useReplace));
    }
    Navigator.pop(context, (row['index'] as int, offset));
  }

  // SearchResult labels use the converted chapter name even when the matching
  // heading inside the excerpt also follows replacement rules.
  String _caption(Map row) => row['convertedTitle'] ?? row['rawTitle'] ?? row['title'];

  Future<BookHits> _searchChapter(int index, String query) async {
    final row = _chapters[index];
    // A cache entry may have been removed since the search screen opened.
    // A search cannot trigger a network fetch to replace it.
    final raw = local ? await db.localChapter(row) : virtualVolume(row)
        ? row['tag'] ?? '' : (await db.cachedChapter(row))?.text;
    if (raw == null) return BookHits();
    final int converter = widget.style['converter'] ?? 0;
    final result = await db.filteredChapter(widget.book, row, raw, useReplace: _useReplace, converter: converter);
    String title = _useReplace ? row['title'] : _caption(row);
    if (!row.containsKey('rawTitle')) {
      title = title.replaceAll(RegExp(r'[\r\n]'), '');
      if (_useReplace || converter != 0) {
        title = (await db.filtered(widget.book, [title], title: true, useReplace: _useReplace, converter: converter)).single;
      }
    }
    final body = await ReadingText.fromChapter(result, widget.style);
    return searchChapterMatches(row: row, title: title, body: body, query: query);
  }

  Future<void> _splitEpub() async {
    final volumes = await _chooseEpub(context, db, widget.book, _chapters.length, widget.save);
    if (volumes == null || !mounted) return;
    if (volumes.isEmpty) {
      _first = 0;
      _last = _chapters.length - 1;
    }
    await _run('EPUB', volumes: volumes.isEmpty ? null : volumes);
  }

  Future<void> _run(String action, {bool upload = false, List<List<int>>? volumes}) async {
    if (_busy || _task != null && action != '搜索') return;
    final keyword = _search.text.trim();
    if (action == '搜索' && keyword.isEmpty) return;
    final generation = ++_request;
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _query = action == '搜索' ? keyword : '';
      _selected = null;
      _busy = true;
      _failed.clear();
      _matches.clear();
      _at = _first;
    });
    Dav? dav;
    try {
      Uri? folder;
      if (upload) {
        dav = await _confirmUpload(context, 1, action);
        if (dav == null || !mounted || generation != _request) return;
        _upload = dav;
      } else if (action == 'TXT' && db.exportPictureFile) {
        folder = await _exportFolder(context, db, widget.save);
        if (folder == null || !mounted || generation != _request) return;
      }
      if (action == '下载缺失' || action == '重新下载') {
        _resume = false;
        final task = _Download(db, widget.book, _chapters, _cached, _first, _last);
        _attach(task);
        unawaited(task.run(action == '重新下载'));
        return;
      }
      if (action == '清空缓存') {
        final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清空本书的全部缓存？'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
            ],
          ),
        );
        if (yes != true || !mounted) return;
        await db.clearText(url);
        _resume = false;
        await cleanMedia(db);
        if (!mounted || generation != _request) return;
        _cached = media ? <int>{} : await db.cachedPages(url);
        return;
      }
      Map? source;
      final selected = volumes?.expand((part) => part) ??
          Iterable<int>.generate(_last - _first + 1, (i) => _first + i);
      for (final i in selected) {
        if (!mounted || generation != _request) return;
        if (_available(i) != (action == '搜索')) continue;
        try {
          if (action == '搜索') {
            final hits = await _searchChapter(i, keyword);
            if (!mounted || generation != _request) return;
            _matches.addAll(hits);
          } else {
            source ??= await db.runtimeSource(await db.source(false, widget.book['origin']));
            await chapterSource(db, widget.book, source, _chapters, i, background: true);
            if (!mounted || generation != _request) return;
            _cached.add(_chapters[i]['index']);
          }
        } catch (e) {
          if (!mounted || generation != _request) return;
          _failed[i] = '$e';
        }
        if (volumes == null) setState(() => _at = i + 1);
      }
      if (!mounted || generation != _request || _failed.isNotEmpty) return;
      if (action == 'TXT' || action == 'EPUB') {
        final files = await _exportVolumes(db, widget.book,
            volumes == null ? _chapters.sublist(_first, _last + 1) : _chapters, action == 'EPUB',
            volumes: volumes, loadCover: widget.loadCover, stopped: () => !mounted || generation != _request,
            progress: (fraction) => setState(() => _at = _first + (fraction * (_last - _first + 1)).round()));
        if (!mounted || generation != _request) return;
        if (folder != null) {
          await saveBookExport(File(files.single.path), folder);
          if (mounted && generation == _request) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.label('export_success', '导出成功'))));
          }
        } else if (dav == null) {
          await SharePlus.instance.share(ShareParams(files: files, title: widget.book['name']));
        } else {
          await dav.uploadBook(files.single);
          if (mounted && generation == _request) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已上传到 WebDAV')));
          }
        }
      } else if (action == '搜索' && _matches.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('所选章节中没有匹配内容')));
      }
    } catch (error) {
      if (mounted && generation == _request) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      dav?.close();
      if (_upload == dav) _upload = null;
      if (mounted && generation == _request && (_task == null || _readerSearch)) setState(() => _busy = false);
    }
  }

  Widget _controls(int count, int missing) => SingleChildScrollView(
    primary: false,
    child: Column(
      children: [
        Text('已离线 ${count - missing}/$count    范围 ${_first + 1} – ${_last + 1}'),
        if (_resume) const Text('已恢复上次范围，点击“下载缺失”继续'),
        if (count > 1)
          RangeSlider(
            max: (count - 1).toDouble(),
            divisions: count - 1,
            values: RangeValues(_first.toDouble(), _last.toDouble()),
            onChanged: _busy
                ? null
                : (range) => setState(() {
                    _matches.clear();
                    _resume = false;
                    _first = range.start.round();
                    _last = range.end.round();
                  }),
          ),
        if (_readerSearch && _task != null)
          Row(children: [
            Expanded(child: Text(_task!.foregroundOnly
                ? '无法启用后台通知，请保持应用在前台'
                : '本书正在下载，可搜索已缓存章节')),
            TextButton(onPressed: _task!.stop, child: const Text('停止下载')),
          ])
        else Wrap(
          spacing: 8,
          children: [
            for (final label in [
              if (!local) ...['下载缺失', '重新下载'],
              if (!media) ...['TXT', 'EPUB'],
            ])
              TextButton(
                onPressed: _busy ? null : () => label == 'EPUB' && db.enableCustomExport ? _splitEpub() : _run(label),
                child: Text(['TXT', 'EPUB'].contains(label) ? '导出 $label' : label),
              ),
            if (!media)
              TextButton(onPressed: _busy ? null : _splitEpub, child: const Text('EPUB 分卷')),
            if (!media)
              PopupMenuButton<String>(
                tooltip: '上传到 WebDAV', enabled: !_busy, icon: const Icon(Icons.cloud_upload_outlined),
                onSelected: (format) => _run(format, upload: true),
                itemBuilder: (_) => [
                  for (final format in ['TXT', 'EPUB']) PopupMenuItem(value: format, child: Text('上传 $format 到 WebDAV')),
                ],
              ),
          ],
        ),
        if (!media && missing > 0) const Text('导出会下载缺失的章节，搜索只查已离线内容。'),
        if (!media)
          TextField(
            controller: _search,
            focusNode: _searchFocus,
            enabled: !_busy,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              if (_matches.isNotEmpty) setState(_matches.clear);
            },
            onSubmitted: (_) => _run('搜索'),
            decoration: InputDecoration(
              hintText: '搜索正文',
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => _run('搜索')),
            ),
          ),
        if (_task != null && !_readerSearch)
          Text(_task!.foregroundOnly ? '无法启用后台通知，请保持应用在前台' : '返回后继续下载，可重新打开本页停止'),
        if (_busy)
          Row(
            children: [
              Expanded(child: LinearProgressIndicator(value: (_at - _first) / (_last - _first + 1))),
              TextButton(onPressed: _cancel, child: const Text('停止')),
            ],
          ),
        if (_failed.isNotEmpty)
          ListTile(title: Text('${_failed.length} 章失败'), subtitle: Text(_failed.values.first, maxLines: 2)),
        if (_downloadFailures.isNotEmpty)
          ListTile(title: Text('下载失败 ${_downloadFailures.length} 章'),
              subtitle: Text(_downloadFailures.values.first, maxLines: 2)),
        if (_matches.isNotEmpty)
          Row(
            children: [
              Expanded(child: InkWell(
                onTap: _busy ? null : _searchFocus.requestFocus,
                child: Text('找到 ${_matches.length} 处'),
              )),
              IconButton(
                tooltip: '首条结果',
                onPressed: () => _scroll.jumpTo(0),
                icon: const Icon(Icons.vertical_align_top),
              ),
              IconButton(
                tooltip: '末条结果',
                onPressed: () => _scroll.jumpTo(_scroll.position.maxScrollExtent),
                icon: const Icon(Icons.vertical_align_bottom),
              ),
            ],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final count = _chapters.length;
    final missing = List.generate(count, (i) => i).where((i) => !_available(i)).length;
    _resultExtent = 32 + 1.5 * (MediaQuery.textScalerOf(context).scale(16) +
        3 * MediaQuery.textScalerOf(context).scale(14));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.book['name']),
        actions: [
          if (!media)
            PopupMenuButton<void>(
              tooltip: '搜索选项',
              enabled: !_busy,
              itemBuilder: (_) => [
                CheckedPopupMenuItem<void>(
                  checked: _useReplace,
                  onTap: () => setState(() {
                    _useReplace = !_useReplace;
                    _matches.clear();
                    _selected = null;
                  }),
                  child: Text(context.label('use_replace', '使用替换')),
                ),
              ],
            ),
          if (!local && _task == null)
            IconButton(
              tooltip: '清空缓存',
              onPressed: _busy ? null : () => _run('清空缓存'),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!))
          : count == 0
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, bounds) => Column(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: bounds.maxHeight * .8),
                        child: _controls(count, missing),
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: _scroll,
                          itemExtent: _matches.isEmpty ? null : _resultExtent,
                          itemCount: _matches.isEmpty ? count : _matches.length,
                          itemBuilder: (context, i) {
                            final hit = _matches.isEmpty ? null : _matches[i];
                            final index = hit?.chapter ?? i;
                            final row = _chapters[index];
                            final current = index == (widget.current ?? widget.book['durChapterIndex']);
                            final emphasis = TextStyle(
                              color: widget.ink ? null : Theme.of(context).colorScheme.primary,
                              decoration: widget.ink ? TextDecoration.underline : null,
                              fontWeight: current ? FontWeight.bold : null,
                            );
                            return ListTile(
                              selected: hit != null && i == _selected,
                              title: Text(_readerSearch ? _caption(row) : hit?.title ?? row['title'], maxLines: hit == null ? null : 1,
                                overflow: hit == null ? null : TextOverflow.ellipsis,
                                style: hit == null ? null : emphasis),
                              subtitle: hit == null
                                  ? null
                                  : Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(text: hit.before.replaceAll('\n', ' ')),
                                          TextSpan(text: _query, style: emphasis),
                                          TextSpan(text: hit.after.replaceAll('\n', ' ')),
                                        ],
                                      ),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: current ? const TextStyle(fontWeight: FontWeight.bold) : null,
                                    ),
                              leading: Icon(
                                _failed.containsKey(index) || _downloadFailures.containsKey(index)
                                    ? Icons.error_outline
                                    : _available(index)
                                    ? Icons.offline_pin
                                    : Icons.cloud_outlined,
                              ),
                              onTap: _busy && hit == null ? null : () => _select(i, row, hit?.position ?? 0),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

final _staging = <String>{};
final _folderName = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

class MediaFiles {
  MediaFiles(this.directory, this.chapter, this.count, this.audio);
  final String directory, chapter;
  final int count;
  final bool audio;
  File file(int i) => File('$directory/$i');
}

Future<Map<int, MediaFiles>> savedMedia(Library db, String url, {int? index}) async {
  final result = <int, MediaFiles>{};
  for (final entry in await db.mediaList(url)) {
    if (index != null && entry[0] != index) continue;
    final List info = jsonDecode(entry[2]);
    final String id = info[0];
    if (!_folderName.hasMatch(id) || info[1] < 1 || info[1] > 4000) continue;
    final files = MediaFiles('${db.directoryPath}/media/$id', entry[1], info[1], info[2]);
    if (await files.file(0).exists()) result[entry[0]] = files;
  }
  return result;
}

Future<void> cleanMedia(Library db) async {
  final root = Directory('${db.directoryPath}/media');
  if (!await root.exists()) return;
  final folders = await root.list(followLinks: false).where((dir) => dir is Directory).toList();
  final live = {..._staging, for (final row in await db.liveMedia()) jsonDecode(row)[0]};
  for (final dir in folders) {
    final id = dir.uri.pathSegments.where((v) => v.isNotEmpty).last;
    if (_folderName.hasMatch(id) && !live.contains(id) && !_staging.contains(id) && await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

Future<void> cacheMediaChapter(
  Library db,
  Map source,
  Map chapter, {
  required Map book,
  required bool audio,
  ChapterContent? page,
  String? nextChapter,
  required bool Function() live,
  required void Function(void Function()) cancel,
}) async {
  final links = page?.images ?? await chapterMedia(db, book, source, chapter, audio: audio,
      nextChapter: nextChapter, live: live, background: true);
  final targets = page != null ? links
      : audio ? [links.first] : [for (final int i in mangaChapter(links, false, false, 0)[3]) links[i]];
  if (targets.isEmpty || targets.length > 4000) throw const FormatException('媒体数量超出范围');
  final id = _uuid();
  final stage = Directory('${db.directoryPath}/media/$id');
  _staging.add(id);
  var published = false;
  try {
    await stage.create(recursive: true);
    for (final (i, target) in targets.indexed) {
      if (!live()) return;
      await downloadMedia(target, source, File('${stage.path}/$i'), audio, cancel);
    }
    if (!live()) return;
    await db.cacheMedia(source, chapter, jsonEncode([id, targets.length, audio]), page: page);
    published = true;
  } finally {
    _staging.remove(id);
    if (!published && await stage.exists()) await stage.delete(recursive: true);
  }
}
