import 'package:flutter/material.dart';

import 'api.dart';
import 'app_labels.dart';
import 'library_sources.dart' show openWeb;
import 'open_android_file.dart';
import 'reader_theme.dart';
import 'source_reader.dart';

typedef ReaderDetails = Future<({String url, (int, int)? jump})?> Function();

Future<bool?> chapterPrompt(BuildContext context, String title, String message, String positive) {
  final colors = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  return showDialog<bool>(
    context: context, barrierColor: const Color(0x99000000),
    builder: (dialog) {
      final actions = [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.label('no', '否'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(positive)),
      ];
      return colors == null
          ? AlertDialog(title: Text(title), content: Text(message), actions: actions)
          : readerAlert(colors, title, Text(message), actions);
    },
  );
}

// view_read_menu.xml places the source beside both chapter lines, with a 1dp margin.
PreferredSizeWidget chapterBar(BuildContext context, Library db, Map book, Map chapter, Map? source, {
  required bool external, required ValueChanged<bool> onBrowser, ValueChanged<BuildContext>? onSource, Color? paperText,
}) {
  final theme = Theme.of(context);
  final colors = context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  final uri = chapterUri(book, chapter);
  final String title = chapter['title'];
  var foreground = theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;
  if (paperText == null) {
    foreground = foreground.withValues(alpha: .7);
  } else {
    final hsv = HSVColor.fromColor(paperText);
    foreground = hsv.withValue((hsv.value * 1.1).clamp(0, 1)).withAlpha(.75).toColor();
  }
  final line = MediaQuery.textScalerOf(context).scale(14) * 22 / 14;
  final height = uri == null ? line : line * 2;
  Future<void> open() async {
    if (uri == null) return;
    try {
      if (external) {
        await openAndroidPage(uri);
      } else {
        await openWeb(context, db, title, uri.toString(), source: chapterWebSource(source, uri), record: false);
      }
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> choose() async {
    final choice = await chapterPrompt(context, context.label('open_fun', '打开方式'),
        context.label('use_browser_open', '是否使用外部浏览器打开？'), context.label('dialog_confirm', '确定'));
    if (context.mounted && choice != null) onBrowser(choice);
  }

  return PreferredSize(preferredSize: Size.fromHeight(height), child: SizedBox(height: height, child: Row(children: [
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final text in [title, if (uri != null) '${uri.origin}${uri.path}'])
        InkWell(
          onTap: uri == null ? null : open,
          onLongPress: uri == null ? null : choose,
          child: Container(height: line, alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, letterSpacing: 0, height: 22 / 14, color: foreground))),
        ),
    ])),
    if (book['origin'] != 'loc_book') Padding(padding: const EdgeInsets.all(1), child: Material(
      color: colors == null ? theme.colorScheme.secondary : Color(colors['accent'] ?? colors['primary']),
      borderRadius: BorderRadius.circular(2),
      child: Builder(builder: (button) => InkWell(
        onTap: onSource == null ? null : () => onSource(button),
        child: Container(constraints: const BoxConstraints(maxWidth: 120), height: height - 2,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Center(widthFactor: 1, child: Text(source?['bookSourceName'] ?? context.label('book_source', '书源'),
            textAlign: TextAlign.center, maxLines: uri == null ? 1 : 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14, letterSpacing: 0, height: 18 / 14)))),
      )),
    )),
  ])));
}
