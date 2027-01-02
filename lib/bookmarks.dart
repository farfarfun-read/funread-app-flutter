import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'file_manager.dart' show exportColors, pickExportFolder;
import 'reader_theme.dart';
import 'toc_search.dart';

typedef BookmarkWrite = Future<void> Function(String, Map<String, dynamic>);
BookmarkWrite bookmarkWriter(Library db) =>
    (action, data) => action == 'delete'
    ? db.removeMark(data['time'])
    : db.editMark(data['time'], data['bookText'], data['content']);

String bookmarkFilename(Map? book, bool markdown, DateTime now) {
  final stamp = now.toIso8601String().substring(2, 19).replaceAll(RegExp('[^0-9]'), '');
  final label = book == null ? stamp : "${book['name']} ${book['author'] ?? ''}".trim();
  final safe = label.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  return "bookmark-${String.fromCharCodes(safe.runes.take(46))}.${markdown ? 'md' : 'json'}";
}

enum BookmarkExport {
  json, markdown, shareJson, shareMarkdown;

  bool get share => this == shareJson || this == shareMarkdown;
  bool get md => this == markdown || this == shareMarkdown;
}

typedef ExportBookmarks = Future<void> Function(List, BookmarkExport);

List<PopupMenuEntry<BookmarkExport>> bookmarkExportMenu(BuildContext context) => [
  for (final (label, save, share) in [
    (context.label('export', '导出'), BookmarkExport.json, BookmarkExport.shareJson),
    (context.label('export_md', '导出(MD)'), BookmarkExport.markdown, BookmarkExport.shareMarkdown),
  ])
    PopupMenuItem(
      value: save,
      padding: EdgeInsets.zero,
      child: Builder(builder: (popup) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => Navigator.pop(popup, share),
        child: Container(
          alignment: AlignmentDirectional.centerStart,
          constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(label),
        ),
      )),
    ),
];

Future<void> exportBookmarks(BuildContext context, List rows, BookmarkExport format, {Map? book}) async {
  if (!context.mounted) return;
  final save = format.share ? null : await pickExportFolder(context, exportColors(context));
  if (!context.mounted || (!format.share && save == null)) return;
  final name = bookmarkFilename(book, format.md, DateTime.now());
  final data = utf8.encode(!format.md ? jsonEncode(rows) : book == null
      ? bookmarkMarkdown(jsonEncode(rows)) : bookMarkdown(book['name'], book['author'] ?? '', rows));
  final mime = format.md ? 'text/markdown' : 'application/json';
  if (save != null) {
    await save(name, data, mime);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.label('export_success', '导出成功'))));
    }
  } else {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(data, mimeType: mime)], fileNameOverrides: [name], title: '导出书签',
    ));
  }
}

class BookmarksScreen extends StatefulWidget {
  const BookmarksScreen({
    super.key,
    required this.load,
    required this.open,
    required this.write,
    required this.export,
    this.background,
    this.singleBook = false,
    this.currentChapter = 0,
    this.query = '',
  });
  final Future<List> Function() load;
  final Future<void> Function(Map) open;
  final BookmarkWrite write;
  final ExportBookmarks export;
  final Color? background;
  final bool singleBook;
  final int currentChapter;
  final String query;
  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  late Future<List> groups = _load();
  ScrollController? _scroll;
  (List, String, int)? _positioned;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Future<List> _load() async {
    final items = await widget.load();
    return widget.singleBook
        ? [
            {'entries': items},
          ]
        : items;
  }

  Future<void> _act(Future<void> Function() change) async {
    try {
      await change();
      if (mounted) {
        setState(() {
          groups = _load();
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  double _lineHeight(double size) => 8 + (MediaQuery.textScalerOf(context).scale(size) * 1.38).ceilToDouble();

  Widget _entry(Map<String, dynamic> entry) {
    Widget line(String field, double size) => Container(
      height: _lineHeight(size),
      padding: const EdgeInsets.all(4),
      child: Text(
        entry[field],
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: size, color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.38),
      ),
    );
    void edit() => _act(
      () => showDialog<void>(
        context: context,
        builder: (_) => BookmarkEditorPanel(item: entry, write: widget.write),
      ),
    );
    void open() => _act(() => widget.open(entry));
    return InkWell(
      onTap: widget.singleBook ? open : edit,
      onLongPress: widget.singleBook ? edit : open,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line('chapterName', 14),
            if (entry['bookText'] != '') line('bookText', 12),
            if (entry['content'] != '') line('content', 12),
          ],
        ),
      ),
    );
  }

  Widget _bookList(List sections, List entries) {
    final matches = tocSearch(widget.query);
    final rows = entries.where((row) => matches(row['chapterName']) || matches(row['content'])).toList();
    final base = 16 + _lineHeight(14) + 1 / MediaQuery.devicePixelRatioOf(context);
    final line = _lineHeight(12);
    double extent(Map row) => base + (row['bookText'] == '' ? 0 : line) + (row['content'] == '' ? 0 : line);
    final position = (sections, widget.query, widget.currentChapter);
    if (_positioned != position) {
      _positioned = position;
      final before = rows.lastIndexWhere((row) => row['chapterIndex'] < widget.currentChapter);
      final offset = rows.take(before < 0 ? 0 : before).fold<double>(0, (sum, row) => sum + extent(row));
      if (_scroll == null) {
        _scroll = ScrollController(initialScrollOffset: offset, keepScrollOffset: false);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _positioned != position || !_scroll!.hasClients) return;
          _scroll!.jumpTo(offset.clamp(0.0, _scroll!.position.maxScrollExtent));
        });
      }
    }
    return ListView.builder(
      controller: _scroll,
      itemCount: rows.length,
      itemExtentBuilder: (i, _) => i < rows.length ? extent(rows[i]) : null,
      itemBuilder: (_, i) => Column(children: [_entry(rows[i]), const ReaderDivider()]),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List>(
    future: groups,
    builder: (context, snapshot) {
      final sections = snapshot.data ?? const [];
      final rows = [for (final section in sections) ...section['entries'] as List];
      final content = snapshot.hasError
          ? Center(
              child: TextButton(
                onPressed: () => setState(() {
                  groups = _load();
                }),
                child: Text('${snapshot.error}，点击重试'),
              ),
            )
          : !snapshot.hasData
          ? const Center(child: CircularProgressIndicator())
          : widget.singleBook
          ? _bookList(sections, rows)
          : CustomScrollView(
              slivers: [
                for (final section in sections) SliverMainAxisGroup(slivers: [
                  PinnedHeaderSliver(
                      child: Container(
                        color: widget.background ?? Theme.of(context).scaffoldBackgroundColor,
                        height: 32,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 16),
                        child: Text(section['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 16, color: Theme.of(context).textButtonTheme.style?.foregroundColor?.resolve({}))),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: section['entries'].length,
                    itemBuilder: (_, i) => _entry(section['entries'][i]),
                  ),
                ]),
              ],
            );
      if (widget.singleBook) return Material(type: MaterialType.transparency, child: content);
      return Scaffold(
        backgroundColor: widget.background,
        appBar: AppBar(
          title: Text(context.label('all_bookmark', '所有书签')),
          actions: [
            readerMenuButton<BookmarkExport>(
              tooltip: context.label('more_options', '更多选项'),
              enabled: snapshot.hasData,
              onSelected: (format) => _act(() => widget.export(rows, format)),
              itemBuilder: bookmarkExportMenu,
            ),
          ],
        ),
        body: SafeArea(child: content),
      );
    },
  );
}

class BookmarkEditorPanel extends StatefulWidget {
  const BookmarkEditorPanel({super.key, required this.item, required this.write});

  final Map<String, dynamic> item;
  final Future<void> Function(String, Map<String, dynamic>) write;

  @override
  State<BookmarkEditorPanel> createState() => BookmarkEditorPanelState();
}

class BookmarkEditorPanelState extends State<BookmarkEditorPanel> {
  late String _text = widget.item['bookText'];
  late String _note = widget.item['content'];
  bool _saving = false;
  String? _error;

  Future<void> _submit(String action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.write(action, {'time': widget.item['time'], 'bookText': _text, 'content': _note});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    void cancel() {
      if (_saving) return;
      Navigator.pop(context);
    }

    final dialog = Dialog(
      constraints: const BoxConstraints(maxWidth: double.infinity),
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppBar(title: Text(context.label('bookmark', '书签')), primary: false, automaticallyImplyLeading: false),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(alignment: AlignmentDirectional.centerStart, child: Text(widget.item['chapterName'])),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    initialValue: _text,
                    maxLines: null,
                    decoration: InputDecoration(labelText: context.label('content', '内容')),
                    onChanged: (value) => _text = value,
                  ),
                  TextFormField(
                    initialValue: _note,
                    maxLines: null,
                    decoration: InputDecoration(labelText: context.label('note_content', '备注内容')),
                    onChanged: (value) => _note = value,
                  ),
                  if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              children: [
                if (widget.item['canDelete'] != false)
                  TextButton(onPressed: _saving ? null : () => _submit('delete'), child: Text(context.label('delete', '删除')))
                else const SizedBox.shrink(),
                Wrap(alignment: WrapAlignment.end, children: [
                  TextButton(onPressed: _saving ? null : cancel, child: Text(context.label('cancel', '取消'))),
                  TextButton(onPressed: _saving ? null : () => _submit('save'), child: Text(context.label('ok', '确认'))),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
    return PopScope(canPop: !_saving, child: dialog);
  }
}
