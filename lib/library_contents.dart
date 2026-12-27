import 'package:flutter/material.dart';

import 'api.dart';
import 'bookmarks.dart';
import 'toc.dart';

Future<(int, int)?> chooseChapter(
  BuildContext context,
  Library db,
  Map book,
  List<Map> chapters,
  int index,
) async {
  return showModalBottomSheet<(int, int)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: .85,
      child: TocScreen(
        entries: chapters,
        index: index,
        load: () => db.marks(book),
        write: bookmarkWriter(db),
        export: shareBookmarks,
      ),
    ),
  );
}
