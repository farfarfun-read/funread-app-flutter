import 'dart:convert';

import 'package:flutter/material.dart';

import 'api.dart';
import 'bookmarks.dart';
import 'library_audio.dart' show reverseAudioToc;
import 'library_offline.dart' show savedMedia;
import 'reader_theme.dart';
import 'toc.dart';

// Keep the reader semantics tree stable until the modal barrier is gone.
Future<T?> readerSheet<T>(BuildContext context, Widget child, {Color? panelColor}) async {
  Future<dynamic>? dismissed;
  final value = await showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: panelColor,
    barrierColor: panelColor == null ? null : Colors.transparent,
    enableDrag: panelColor == null,
    shape: panelColor == null ? null : const RoundedRectangleBorder(),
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
  bool? useReplace,
  ValueChanged<bool>? onReplace,
  Future<void> Function()? onRule,
  bool splitLong = true,
  Future<void> Function(bool)? onSplit,
  bool persistOrder = true,
  Future<void> Function((int, int)?)? onReordered,
}) async {
  final colors = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  final cached = book['origin'] == 'loc_book' || book['origin'] == null ? null
      : ((book['type'] as int? ?? 0) & 96) != 0
      ? (await savedMedia(db, book['bookUrl'])).keys.toSet() : await db.cachedPages(book['bookUrl']);
  // The open reader's directory predates text fetched by reading and preloading.
  if (onReordered != null && cached != null && cached.isNotEmpty && ((book['type'] as int? ?? 0) & 8) != 0) {
    final fresh = await db.directory(book['bookUrl']);
    final words = {for (final row in fresh) if (row['wordCount'] != null) row['url']: row['wordCount']};
    chapters = [for (final row in chapters) words.containsKey(row['url']) ? {...row, 'wordCount': words[row['url']]} : row];
  }
  final pdf = book['origin'] == 'loc_book' && (book['bookUrl'] as String).endsWith('.pdf');
  final replace = useReplace ?? (!pdf && db.tocUiUseReplace);
  if (!pdf && chapters.isNotEmpty && !chapters.first.containsKey('rawTitle')) {
    // Audio, manga and preview queues still need their original titles for
    // source requests, saving a book and resuming playback.
    chapters = [for (final chapter in chapters) {...chapter}];
    await db.displayTitles(book, chapters);
  }
  if (!context.mounted) return null;
  Future<void> Function()? afterClose;
  final saved = persistOrder && chapters.isNotEmpty && book['lastCheckTime'] is int && !pdf;
  var changed = false;
  Future<int> reorder(bool flipped) async {
    final config = jsonDecode(book['readConfig'] ?? 'null');
    final reversed = (config is Map && config['reverseToc'] == true) != flipped;
    final anchor = chapters.first;
    final int original = anchor['index'];
    final int index = flipped ? original : book['totalChapterNum'] - 1 - original;
    final count = (book['type'] as int) & 32 != 0
        ? await reverseAudioToc(db, book, index, anchor['url'], reversed)
        : await db.reverseToc(book, index, anchor['url'], reversed);
    changed = true;
    return count;
  }
  final route = MaterialPageRoute<(int, int)>(
    builder: (page) => InheritedTheme.captureAll(
      context,
      TocScreen(
        entries: chapters,
        cached: cached,
        colors: colors,
        showWords: showWords,
        onWords: onWords,
        useReplace: replace,
        onReplace: onReplace,
        onReverse: saved ? reorder : null,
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
        export: (rows, format) => exportBookmarks(page, rows, format, book: book),
      ),
    ),
  );
  var choice = await Navigator.push(context, route);
  await route.completed;
  // TocActivity returns the opening index at offset zero on back after a successful reversal.
  if (changed && afterClose == null) choice ??= (index, 0);
  if (changed && context.mounted && onReordered != null) await onReordered(choice);
  if (context.mounted) await afterClose?.call();
  return changed && onReordered != null ? null : choice;
}
