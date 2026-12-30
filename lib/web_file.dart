import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'app_labels.dart';
import 'diagnostics.dart';
import 'export_files.dart';
import 'library_offline.dart';
import 'open_android_file.dart';
import 'reader_choice.dart';
import 'reader_theme.dart';
import 'source_reader.dart';
import 'wait.dart';

typedef WebFile = ({Uri url, String name});

bool savedWebFile(Map book) {
  final int type = book['type'] ?? 0;
  return book['origin'] != 'loc_book' && type & 1024 == 0 && (type == 3 || const {128, 136}.contains(type & 488));
}

Future<(Map, Map)> savedWebFileDetails(Library db, Map book) async {
  final source = await db.runtimeSource(await db.source(false, book['origin']));
  await _checkSource(db, source, book);
  final data = await onlineDetails(source, book);
  return (source, {...data, 'name': book['name'], 'author': book['author']});
}

Future<String?> importSavedWebFile(BuildContext context, Library db, Map book, {
  Future<Uri?> Function()? bookFolder, Map? colors,
}) async {
  final (source, data) = await savedWebFileDetails(db, book);
  if (!context.mounted) return null;
  return importWebFile(context, db, source, data, previous: book, bookFolder: bookFolder, colors: colors);
}

String _suffix(String name) =>
    RegExp(r'\.([a-zA-Z0-9]{1,5})$').firstMatch(name)?.group(1)?.toLowerCase() ?? '';

// The legacy download selector accepts a smaller set than the local document picker.
bool _supported(String extension) => extension != 'md' && bookExtensions.contains(extension);

final _unsafe = RegExp(r'[/\\\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');

Future<WebFile> webFileChoice(Map source, Map book, String link) async {
  final (:url, :type) = webFileTarget(link);
  String? name;
  String? hint;
  if (url.data case final data?) {
    hint = switch (data.mimeType.toLowerCase()) {
      'text/plain' => 'txt',
      'application/epub+zip' => 'epub',
      'application/pdf' => 'pdf',
      'application/zip' => 'zip',
      'application/x-7z-compressed' => '7z',
      'application/x-rar-compressed' => 'rar',
      'application/x-mobipocket-ebook' => 'mobi',
      _ => null,
    };
  } else {
    name = url.pathSegments.lastOrNull;
    if (const {'', 'php', 'html'}.contains(_suffix(name ?? ''))) {
      name = null;
      try {
        name = await webFileHeader(url, source);
      } on Exception {
        // Servers may not support HEAD. Fall back to the rule's extension hint.
      }
    }
  }
  final String author = book['author'] ?? '';
  if (name == null || name.isEmpty || name.contains(_unsafe) || name.length > 512) {
    final base = author.isEmpty ? book['name'] : "${book['name']} 作者：$author";
    name = "$base.${type ?? hint ?? 'ext'}";
  }
  return (url: url, name: name.replaceAll(_unsafe, '_'));
}

// Keep filenames and cancellation handles on the details page, never in source rule maps.
class WebFileChoices {
  WebFileChoices(this.source, this.book) : _links = List<String>.from(book['downloadUrls'] ?? const []);

  final Map source, book;
  final List<String> _links;
  final _names = <int, Future<WebFile>>{};
  final _requests = <int, VoidCallback>{};
  final _failed = <int>{};
  bool _stopped = false;

  Future<WebFile> _name(int index) => _names.putIfAbsent(index, () {
    VoidCallback? pending;
    return cancellableSourceRequest(
      () => webFileChoice(source, book, _links[index]),
      (cancel) => _requests[index] = pending = cancel,
    ).whenComplete(() {
      if (_requests[index] == pending) _requests.remove(index);
    });
  });

  Future<void> prepare(Library db) async {
    // Probe a bounded number of same-origin mirrors in order. Other requests wait for the picker.
    final site = Uri.tryParse(source['bookSourceUrl'] ?? '');
    if (site == null || site.host.isEmpty || !const {'https', 'http'}.contains(site.scheme)) return;
    try {
      await _checkSource(db, source, book);
      for (final (index, link) in _links.take(8).indexed) {
        if (_stopped) return;
        final url = webFileTarget(link).url;
        if (url.hasAuthority && url.origin == site.origin) await _name(index);
      }
    } on Exception {
      // The picker retries unfinished lookups and checks the source again on user action.
    }
  }

  void cancel() {
    _stopped = true;
    for (final entry in _requests.entries) {
      _names.remove(entry.key);
      entry.value();
    }
    _requests.clear();
  }
}

Future<(int, WebFile)?> _choose(BuildContext context, WebFileChoices choices, Map? colors) async {
  if (choices._links.isEmpty) throw const FormatException('下载链接为空');
  final visible = [for (final i in choices._links.asMap().keys) if (!choices._failed.contains(i)) i];
  if (visible.isEmpty) throw const FormatException('下载链接均已失效，请刷新书籍详情后重试');
  var active = true;
  final loading = context.label('loading', '加载中…');
  try {
    final index = await readerChoice(
      context, context.label('download_and_import_file', '导入在线书籍文件'), visible, colors: colors,
      itemBuilder: (index, option) => FutureBuilder<WebFile>(
        // A closing route can rebuild during the exit animation. Never restart a cancelled HEAD.
        future: active ? choices._name(visible[index]) : null,
        builder: (_, result) => option(
          result.data?.name ?? (result.hasError ? '下载链接无效' : loading), enabled: result.hasData,
        ),
      ),
    );
    return index == null ? null : (visible[index], await choices._name(visible[index]));
  } finally {
    active = false;
    choices.cancel();
  }
}

Future<void> _checkSource(Library db, Map source, Map book) async {
  final String id = source['bookSourceUrl'];
  final current = await db.source(false, id);
  final enabled = book['fromExplore'] == true
      ? current['enabledExplore'] == 1 && (current['exploreUrl'] ?? '').trim().isNotEmpty
      : current['enabled'] == 1;
  if (book['origin'] != id || !enabled || current['bookSourceType'] != 3 ||
      current['lastUpdateTime'] != source['lastUpdateTime'] ||
      await db.sourceVariable(id) != (source[#variable] ?? '')) {
    throw const FormatException('书源已变更，请刷新后重试');
  }
}

Future<bool> _download(BuildContext context, Map source, WebFile file, File target) async {
  final navigator = Navigator.of(context);
  VoidCallback? close;
  var cancelled = false;
  void cancel() {
    cancelled = true;
    close?.call();
  }
  final theme = Theme.of(context).colorScheme;
  final dialog = DialogRoute<void>(
    context: context, barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) { if (!popped) cancel(); },
      child: AlertDialog(
        contentPadding: EdgeInsets.zero,
        content: waitMessage(context, context.label('downloading', '下载中…'), theme.onSurface, theme.primary),
        actions: [
          TextButton(onPressed: cancel, child: Text(context.label('dialog_cancel', '取消'))),
        ],
      ),
    ),
  );
  unawaited(navigator.push(dialog));
  try {
    await cancellableSourceRequest(
      () => downloadWebFile(file.url, source, target),
      (abort) {
        close = abort;
        if (cancelled) abort();
      },
    );
    return !cancelled && context.mounted && dialog.isActive;
  } catch (error) {
    if (cancelled) return false;
    if (error is FormatException) rethrow;
    throw const FormatException('书籍下载失败，请检查网络或刷新后重试');
  } finally {
    if (dialog.isActive) navigator.removeRoute(dialog);
  }
}

Future<String?> importWebFile(BuildContext context, Library db, Map source, Map book, {
  Map<int, String> groups = const {},
  Future<Uri?> Function()? bookFolder,
  Map? previous,
  Map? colors,
  WebFileChoices? choices,
}) async {
  await _checkSource(db, source, book);
  if (!context.mounted) return null;
  final cached = choices != null && identical(choices.source, source) &&
      identical(choices.book['downloadUrls'], book['downloadUrls']);
  final available = cached ? choices : WebFileChoices(source, book);
  final choice = await _choose(context, available, colors);
  if (!context.mounted || choice == null) return null;
  final (index, file) = choice;
  final suffix = _suffix(file.name);
  final archive = archiveExtensions.contains(suffix);
  final external = !archive && !_supported(suffix);
  if (external) {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await readerDialog<bool>(
      context: context,
      builder: (dialog) => readerAlert(
        colors ?? {
          'text': scheme.onSurface.toARGB32(), 'background': scheme.surface.toARGB32(), 'primary': scheme.primary.toARGB32(),
        },
        dialog.label('draw', '提醒'),
        Text(dialog.label('file_not_supported', '文件 %1\$s 不受支持，是否继续打开？').replaceFirst(r'%1$s', file.name)),
        [Padding(padding: const EdgeInsets.only(left: 4), child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(80, 48),
                  textStyle: const TextStyle(fontSize: 14, letterSpacing: 0)),
              onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('open_fun', '打开方式')),
            )),
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('no', '否'))),
          ],
        ))], fullWidth: true,
      ),
    );
    if (confirmed != true || !context.mounted) return null;
  }
  final folder = await bookFolder?.call();
  if (bookFolder != null && folder == null || !context.mounted) return null;
  final stem = await exportFilename(book['name'], book['author'] ?? '', db.bookExportFileName);
  final base = stem.trim().replaceAll(_unsafe, '_');
  if (base.isEmpty || utf8.encode(base).length > 240) throw const FormatException('书籍文件名无效或过长');
  final name = "$base.${suffix.isEmpty ? 'ext' : suffix}";
  final parent = external
      ? (await getExternalCacheDirectories())?.firstOrNull
      : await Directory('${db.directoryPath}/books').create(recursive: true);
  if (parent == null) throw const FileSystemException('应用专属目录不可用');
  final stage = await parent.createTemp('web-');
  var opened = false;
  try {
    await _checkSource(db, source, book);
    final download = File('${stage.path}/$name');
    try {
      if (!context.mounted || !await _download(context, source, file, download) || !context.mounted) return null;
    } on FormatException {
      // Android drops a failed mirror until details are refreshed. A cancelled
      // download or folder selection keeps it available for another attempt.
      available._failed.add(index);
      rethrow;
    }
    if (external) {
      await _checkSource(db, source, book);
      if (folder != null) await saveSharedBook(download, name, folder);
      if (context.mounted) {
        await openAndroidFile(download);
        opened = true;
      }
      return null;
    }
    var original = download;
    var localName = name;
    if (archive) {
      final entries = (await db.unpack(download.path)).where((row) => _supported(_suffix(row[1]))).toList();
      if (!context.mounted) return null;
      if (entries.isEmpty) throw FormatException(context.label('unsupport_archivefile_entry', '压缩文件内没有支持的文件'));
      final index = entries.length == 1 ? 0 : await readerChoice(
        context, context.label('import_select_book', '导入选择书籍'), [for (final row in entries) row[1]], colors: colors,
      );
      if (index == null || !context.mounted) return null;
      final choice = entries[index];
      original = File('${stage.path}/entries/${choice[0]}');
      localName = '$base.${_suffix(choice[1])}';
    }
    final path = await importPrivateBook(db, Directory(db.directoryPath), localName, (target) async {
      await original.rename(target);
    }, previous: previous, archiveName: archive ? name : null, groups: groups, webFile: {
      'origin': book['origin'], 'revision': source['lastUpdateTime'], 'sourceVariable': source[#variable] ?? '',
      if (book['fromExplore'] == true) 'fromExplore': true,
      'savedRevision': ?previous?['lastCheckTime'],
      'name': book['name'], 'author': book['author'] ?? '',
      for (final key in ['intro', 'coverUrl', 'customCoverUrl']) key: ?book[key],
    });
    if (folder != null) {
      try {
        final library = Directory(db.directoryPath);
        if (archive) await saveSharedBook(download, name, folder, library: library);
        await saveSharedBook(File(path), localName, folder, library: library);
      } on Exception catch (error, stack) {
        diagnostics.record('另存在线文件', error, stack);
        if (context.mounted) {
          final reason = error is FileSystemException && (error.path ?? '').isEmpty && error.osError == null
              ? error.message : '请检查目录授权、剩余空间或同名文件';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已加入书架，另存原文件失败。$reason')));
        }
      }
    }
    return path;
  } finally {
    // An external viewer reads the granted, single cache file after startActivity returns.
    if (!opened) await stage.delete(recursive: true);
  }
}
