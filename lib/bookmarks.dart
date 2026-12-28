import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'reader_theme.dart';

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

Future<void> exportBookmarks(BuildContext context, List rows, bool markdown, {Map? book}) async {
  if (!context.mounted) return;
  final save = await showDialog<bool>(
    context: context,
    builder: (dialog) => SimpleDialog(title: const Text('导出书签'), children: [
      SimpleDialogOption(onPressed: () => Navigator.pop(dialog, true), child: const Text('保存文件')),
      SimpleDialogOption(onPressed: () => Navigator.pop(dialog, false), child: const Text('分享')),
    ]),
  );
  if (save == null || !context.mounted) return;
  final name = bookmarkFilename(book, markdown, DateTime.now());
  final data = utf8.encode(!markdown ? jsonEncode(rows) : book == null
      ? bookmarkMarkdown(jsonEncode(rows)) : bookMarkdown(book['name'], book['author'] ?? '', rows));
  final mime = markdown ? 'text/markdown' : 'application/json';
  if (save) {
    final saved = await FlutterFileDialog.saveFile(params: SaveFileDialogParams(
      fileName: name, data: data, mimeTypesFilter: [mime],
    ));
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('导出成功')));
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
    this.query = '',
  });
  final Future<List> Function() load;
  final Future<void> Function(Map) open;
  final BookmarkWrite write;
  final Future<void> Function(List, bool) export;
  final Color? background;
  final bool singleBook;
  final String query;
  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  late Future<List> groups = _load();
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

  Widget _entry(Map<String, dynamic> entry) {
    Widget line(String field, double size) => Padding(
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
    return InkWell(
      onTap: () => _act(() => widget.open(entry)),
      onLongPress: edit,
      child: Row(
        children: [
          Expanded(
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
          ),
          IconButton(tooltip: '编辑书签', onPressed: edit, icon: const Icon(Icons.edit_outlined)),
        ],
      ),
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
          : rows.isEmpty
          ? widget.singleBook ? const Center(child: Text('暂无书签')) : const SizedBox.shrink()
          : CustomScrollView(
              slivers: [
                for (final section in sections) ...[
                  if (!widget.singleBook)
                    PinnedHeaderSliver(
                      child: Container(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        height: 32,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 16),
                        child: Text(section['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: section['entries'].length,
                    itemBuilder: (_, i) {
                      final Map<String, dynamic> entry = section['entries'][i];
                      if (widget.query.isNotEmpty &&
                          ![
                            'chapterName',
                            'bookText',
                            'content',
                          ].any((k) => entry[k].toString().contains(widget.query))) {
                        return const SizedBox.shrink();
                      }
                      return Column(children: [_entry(entry), const ReaderDivider()]);
                    },
                  ),
                ],
              ],
            );
      if (widget.singleBook) return Material(type: MaterialType.transparency, child: content);
      return Scaffold(
        backgroundColor: widget.background,
        appBar: AppBar(
          title: Text(context.label('all_bookmark', '所有书签')),
          actions: [
            PopupMenuButton<bool>(
              tooltip: context.label('more_options', '更多选项'),
              onSelected: (md) => _act(() => widget.export(rows, md)),
              itemBuilder: (_) => [
                PopupMenuItem(enabled: rows.isNotEmpty, value: false, child: const Text('导出 JSON')),
                PopupMenuItem(enabled: rows.isNotEmpty, value: true, child: const Text('导出 Markdown')),
              ],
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
    String label(String id) =>
        const {"bookmark": "书签", "content": "内容", "note": "备注", "delete": "删除", "ok": "确认", "cancel": "取消"}[id]!;
    void cancel() {
      if (_saving) return;
      Navigator.pop(context);
    }

    final dialog = Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppBar(title: Text(label('bookmark')), primary: false, automaticallyImplyLeading: false),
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
                    decoration: InputDecoration(labelText: label('content')),
                    onChanged: (value) => _text = value,
                  ),
                  TextFormField(
                    initialValue: _note,
                    maxLines: null,
                    decoration: InputDecoration(labelText: label('note')),
                    onChanged: (value) => _note = value,
                  ),
                  if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ),
            ),
          ),
          Row(
            children: [
              if (widget.item['canDelete'] != false)
                TextButton(onPressed: _saving ? null : () => _submit('delete'), child: Text(label('delete'))),
              const Spacer(),
              TextButton(onPressed: _saving ? null : cancel, child: Text(label('cancel'))),
              TextButton(onPressed: _saving ? null : () => _submit('save'), child: Text(label('ok'))),
            ],
          ),
        ],
      ),
    );
    return dialog;
  }
}
