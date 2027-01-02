import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uri_content/uri_content.dart';

import 'api.dart' show Library;
import 'app_labels.dart';
import 'document_tree.dart';
import 'library_offline.dart' show archiveExtensions, bookExtensions, importPrivateBook;
import 'reader_choice.dart';
import 'reader_theme.dart';

bool bookFilename(String name) =>
    name.contains('.') &&
    !name.contains(RegExp(r'[/\\\x00]')) &&
    const [...bookExtensions, ...archiveExtensions].contains(name.split('.').last.toLowerCase());

String? bookArchiveName(Map book) {
  final origin = book['origin'];
  final value = book['readConfig'];
  Object? name;
  if (origin is String && (origin.startsWith('loc_book::') || origin.startsWith('webDav::'))) {
    name = origin.split('::').last.split('/').last;
  } else if (value != null) {
    try {
      final config = value is String ? jsonDecode(value) : value;
      if (config is Map) name = config['archiveName'];
    } on FormatException {
      return null;
    }
  }
  if (name is! String || !bookFilename(name) || !archiveExtensions.contains(name.split('.').last.toLowerCase())) {
    return null;
  }
  return name;
}

// ImportBookViewModel uses the original numeric chunk length before comparing its digits.
int compareBookFiles(StorageDocument left, StorageDocument right, int sort) {
  if (left.folder != right.folder) return left.folder ? -1 : 1;
  final byField = switch (sort) {
    1 => right.size.compareTo(left.size),
    2 => right.modified.compareTo(left.modified),
    _ => 0,
  };
  return byField != 0 ? byField : compareBookNames(left.name, right.name);
}

int compareBookNames(String a, String b) {
  bool digit(int code) => code >= 48 && code <= 57;
  int end(String name, int index) {
    final numeric = digit(name.codeUnitAt(index++));
    while (index < name.length && digit(name.codeUnitAt(index)) == numeric) {
      index++;
    }
    return index;
  }

  var start = 0;
  while (start < a.length && start < b.length) {
    final i = end(a, start), j = end(b, start);
    if (digit(a.codeUnitAt(start)) && digit(b.codeUnitAt(start)) && i != j) return i - j;
    final order = a.substring(start, i).compareTo(b.substring(start, j));
    if (order != 0) return order;
    start = i;
  }
  return a.length.compareTo(b.length);
}

String bookFileSize(int bytes) {
  if (bytes <= 0) return '0';
  const units = ['b', 'kb', 'M', 'G', 'T'];
  var size = bytes.toDouble();
  var at = 0;
  while (size >= 1024 && at < units.length - 1) {
    size /= 1024;
    at++;
  }
  // DecimalFormat("#,##0.##") rounds exact ties to the nearest even digit.
  final hundredths = size * 100;
  final lower = hundredths.floor();
  final rounded = hundredths - lower == .5 && lower.isEven ? lower : hundredths.round();
  final label = (rounded / 100)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceFirstMapped(RegExp(r'^(\d)(\d{3})(?=\.|$)'), (match) => '${match[1]},${match[2]}');
  return '$label ${units[at]}';
}

String bookFileDate(int milliseconds) {
  if (milliseconds < -8640000000000000 || milliseconds > 8640000000000000) return '';
  return DateTime.fromMillisecondsSinceEpoch(milliseconds).toString().substring(0, 16).replaceAll('-', '/');
}

Stream<List<StorageDocument>> localBookFiles(Uri folder, {bool scan = false, bool persist = false}) async* {
  final queue = <Uri>[folder];
  final visited = <Uri>{folder};
  // Query a bounded number of folders at a time, yielding results while a large tree is scanned.
  while (queue.isNotEmpty) {
    final batch = queue.take(8).toList();
    queue.removeRange(0, batch.length);
    final results = await Future.wait([
      for (final entry in batch) documentChildren(entry, persist: persist && entry == folder, writable: true),
    ]);
    final rows = <StorageDocument>[];
    for (final doc in results.expand((list) => list)) {
      if (!scan && doc.name.startsWith('.')) continue;
      if (doc.folder) {
        if (!scan) {
          rows.add(doc);
        } else if (visited.add(doc.uri)) {
          queue.add(doc.uri);
        }
      } else if (bookFilename(doc.name)) {
        rows.add(doc);
      }
    }
    yield rows;
  }
}

Future<void> copyLocalBook(StorageDocument doc, String path) async {
  if (doc.folder || !bookFilename(doc.name)) throw const FormatException('文件类型无效');
  final target = File(path);
  if (doc.uri.scheme == 'file') {
    final file = File.fromUri(doc.uri);
    final stat = await file.stat();
    if (await file.resolveSymbolicLinks() != file.path ||
        stat.type != FileSystemEntityType.file ||
        stat.size != doc.size ||
        stat.modified.millisecondsSinceEpoch != doc.modified) {
      throw const FileSystemException('文件已变化，请刷新列表');
    }
    await file.copy(path);
  } else if (doc.uri.scheme == 'content' &&
      doc.uri.pathSegments.length == 4 &&
      doc.uri.pathSegments.first == 'tree' &&
      doc.uri.pathSegments[2] == 'document') {
    final sink = target.openWrite();
    try {
      await sink.addStream(UriContent().getContentStream(doc.uri, bufferSize: 512 << 10));
    } finally {
      await sink.close();
    }
  } else {
    throw const FileSystemException('文件地址无效');
  }
  if (doc.size > 0 && await target.length() != doc.size) throw const FileSystemException('文件长度已变化');
}

Future<StorageDocument?> savedArchiveDocument(Uri folder, String name) async {
  final matches = (await documentChildren(folder)).where((doc) => !doc.folder && doc.name == name);
  if (matches.length > 1) throw const FormatException('书籍目录内有多个同名压缩包');
  return matches.firstOrNull;
}

Future<Map?> chooseStoredBook(BuildContext context, List<Map> books) async {
  if (books.length <= 1) return books.firstOrNull;
  return showDialog<Map>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: Text(context.label('start_read', '开始阅读')),
      children: [
        for (final row in books)
          ListTile(title: Text(row['name']), subtitle: Text(row['author'] ?? ''), onTap: () => Navigator.pop(dialog, row)),
      ],
    ),
  );
}

String linkLocalBookMessage(String name, Map book) {
  final author = book['author'] as String? ?? '';
  final byline = author.isEmpty ? '' : '（$author）';
  return '将「$name」关联到《${book['name']}》$byline？请确认是原文件。将按章节名或序号匹配阅读进度和书签。';
}

Future<bool?> confirmLocalImport(BuildContext context, Map colors, String message) => readerDialog<bool>(
  context: context,
  builder: (dialog) => readerAlert(colors, context.label('draw', '提醒'), Text(message), [
    TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
    TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
  ]),
);

// Local and WebDAV imports can leave only some of the archive's entries on the shelf.
Future<String?> chooseArchiveBook(
  BuildContext context, Library db, Directory directory, Map colors, String archiveName,
  List<Map> stored, Future<void> Function(String) save, {
  String? charset, Map<int, String> groups = const {}, Future<void> Function(File)? onExtracted,
}) async {
  final root = await Directory('${directory.path}/books').create(recursive: true);
  final stage = await root.createTemp('read-');
  try {
    final path = '${stage.path}/archive';
    await save(path);
    if (!context.mounted) return null;
    final List entries;
    try {
      entries = await db.unpack(path);
    } on FormatException {
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法读取压缩包，使用书架上的副本')));
      return (await chooseStoredBook(context, stored))?['bookUrl'];
    }
    if (!context.mounted) return null;
    if (entries.isEmpty) {
      throw FormatException(context.label('unsupport_archivefile_entry', '压缩文件内没有支持的文件'));
    }
    await onExtracted?.call(File(path));
    if (!context.mounted) return null;
    final index = entries.length == 1 ? 0 : await readerChoice(
      context, context.label('start_read', '开始阅读'), [for (final row in entries) row[1]], colors: colors,
    );
    if (!context.mounted || index == null) return null;
    final String name = entries[index][1];
    final matches = [
      for (final row in await db.books())
        if (row['originName'] == name && (row['origin'] == 'loc_book' || ((row['type'] ?? 0) as int) & 256 != 0)) row,
    ];
    if (!context.mounted) return null;
    final previous = await chooseStoredBook(context, matches);
    if (!context.mounted || matches.isNotEmpty && previous == null) return null;
    if (previous != null) {
      final String url = previous['bookUrl'];
      if (!url.startsWith('pending-local:') || bookArchiveName(previous) != archiveName) return url;
    }
    final message = previous == null
        ? context.label('no_book_found_bookshelf', '未在书架上找到所选书籍, 是否重新导入？')
        : linkLocalBookMessage(name, previous);
    final confirmed = await confirmLocalImport(context, colors, message);
    if (!context.mounted || confirmed != true) return null;
    // Use the staging key, not a substring search on the displayed name.
    final file = File('${stage.path}/entries/${entries[index][0]}');
    return await importPrivateBook(db, directory, name, (target) async {
      await file.rename(target);
    }, charset: charset, previous: previous, groups: previous == null ? groups : const {},
        archiveName: previous == null ? archiveName : null);
  } finally {
    await stage.delete(recursive: true);
  }
}
