import 'package:flutter/material.dart';

import 'api.dart';
import 'bookmarks.dart';
import 'library_offline.dart' show savedMedia;
import 'reader_theme.dart';
import 'toc.dart';

// Keep the reader semantics tree stable until the modal barrier is gone.
Future<T?> readerSheet<T>(BuildContext context, Widget child) async {
  Future<dynamic>? dismissed;
  final value = await showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      dismissed = ModalRoute.of(sheet)?.completed;
      return child;
    },
  );
  await dismissed;
  return value;
}

Future<(int, int)?> chooseChapter(
  BuildContext context,
  Library db,
  Map book,
  List<Map> chapters,
  int index, {
  bool showWords = true,
  ValueChanged<bool>? onWords,
  bool useReplace = false,
  ValueChanged<bool>? onReplace,
  Future<void> Function()? onRule,
  bool splitLong = true,
  Future<void> Function(bool)? onSplit,
}) async {
  final colors = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  final cached = book['origin'] == 'loc_book' || book['origin'] == null ? null
      : ((book['type'] as int? ?? 0) & 96) != 0
      ? (await savedMedia(db, book['bookUrl'])).keys.toSet() : await db.cachedPages(book['bookUrl']);
  if (!context.mounted) return null;
  Future<void> Function()? afterClose;
  final route = MaterialPageRoute<(int, int)>(
    builder: (page) => InheritedTheme.captureAll(
      context,
      TocScreen(
        entries: chapters,
        cached: cached,
        colors: colors,
        showWords: showWords,
        onWords: onWords,
        useReplace: useReplace,
        onReplace: onReplace,
        onRule: onRule == null ? null : () {
          afterClose = onRule;
          Navigator.pop(page);
        },
        splitLong: splitLong,
        onSplit: onSplit == null ? null : (value) {
          afterClose = () => onSplit(value);
          Navigator.pop(page);
        },
        index: index,
        load: () => db.marks(book),
        write: bookmarkWriter(db),
        export: (rows, md) => exportBookmarks(page, rows, md, book: book),
      ),
    ),
  );
  final choice = await Navigator.push(context, route);
  await route.completed;
  if (context.mounted) await afterClose?.call();
  return choice;
}
