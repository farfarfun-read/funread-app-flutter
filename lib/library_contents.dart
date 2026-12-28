import 'package:flutter/material.dart';

import 'api.dart';
import 'bookmarks.dart';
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
}) async {
  final colors = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  var editRule = false;
  final route = MaterialPageRoute<(int, int)>(
    builder: (page) => InheritedTheme.captureAll(
      context,
      TocScreen(
        entries: chapters,
        colors: colors,
        showWords: showWords,
        onWords: onWords,
        useReplace: useReplace,
        onReplace: onReplace,
        onRule: onRule == null ? null : () {
          editRule = true;
          Navigator.pop(page);
        },
        index: index,
        load: () => db.marks(book),
        write: bookmarkWriter(db),
        export: shareBookmarks,
      ),
    ),
  );
  final choice = await Navigator.push(context, route);
  await route.completed;
  if (editRule && context.mounted) await onRule!();
  return choice;
}
