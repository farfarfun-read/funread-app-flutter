import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'reader_theme.dart' show readerMenuButton;
import 'reading_settings.dart' show ReadingText;
import 'package:flutter/services.dart';

class ChapterEditorPanel extends StatefulWidget {
  const ChapterEditorPanel({
    super.key,
    required this.title,
    this.displayTitle,
    this.formatTitle,
    required this.body,
    required this.offset,
    required this.edited,
    this.saveOnExit = false,
    required this.save,
    required this.reset,
  });

  final String title;
  final String? displayTitle;
  final Future<String> Function(String)? formatTitle;
  final ReadingText body;
  final int offset;
  final bool edited, saveOnExit;
  final Future<void> Function(String title, String? body) save;
  final Future<ReadingText> Function() reset;

  @override
  State<ChapterEditorPanel> createState() => _ChapterEditorState();
}

class _ChapterEditorState extends State<ChapterEditorPanel> {
  final _controller = TextEditingController();
  late String _initial;
  late List<TextRange> _indents;
  final _scroll = ScrollController();
  final _field = GlobalKey();
  late String _title = widget.title;
  late String _displayTitle = widget.displayTitle ?? widget.title;
  bool _loading = false, _restored = false;
  static const _style = TextStyle(fontSize: 18, height: ui.kTextHeightNone, letterSpacing: 0);

  @override
  void initState() {
    super.initState();
    _load(widget.body);
  }

  void _load(ReadingText body) {
    _controller.text = _initial = body.text;
    var added = 0;
    _indents = [];
    for (final change in body.indents) {
      final int start = change[0], end = change[1];
      _indents.add(TextRange(start: start + added, end: end));
      added = end - start;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final field = _field.currentContext!;
      final painter = TextPainter(
        text: TextSpan(text: body.text, style: _style),
        textDirection: Directionality.of(field),
        textScaler: MediaQuery.textScalerOf(field),
      )..layout(maxWidth: field.size!.width - 16);
      final offset = body.rendered(widget.offset).clamp(0, body.text.length);
      final top = painter.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
      painter.dispose();
      _scroll.jumpTo(top.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  // Strip only untouched, display-only indentation. Original spaces and pasted text belong to the user.
  TextEditingValue _trackIndents(TextEditingValue before, TextEditingValue after) {
    final old = before.text, next = after.text;
    if (_indents.isEmpty || old == next) return after;
    int left = 0, right = old.length;
    final delta = next.length - old.length;
    while (left < old.length && left < next.length && old[left] == next[left]) {
      left++;
    }
    while (right > left && right + delta > left && old[right - 1] == next[right + delta - 1]) {
      right--;
    }
    _indents = [
      for (final range in _indents)
        if (range.end <= left) range
        else if (range.start >= right) TextRange(start: range.start + delta, end: range.end + delta),
    ];
    return after;
  }

  String get _body {
    final text = _controller.text;
    final result = StringBuffer();
    var start = 0;
    for (final range in _indents) {
      result.write(text.substring(start, range.start));
      start = range.end;
    }
    return (result..write(text.substring(start))).toString();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _rename() async {
    var name = _title;
    final title = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('edit', '编辑')),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        content: TextFormField(initialValue: name, autofocus: true, onChanged: (value) => name = value),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, name.trim()), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      ),
    );
    if (!mounted || title == null || title.isEmpty || title == _title) return;
    setState(() => _loading = true);
    try {
      final display = await widget.formatTitle?.call(title) ?? title;
      if (!mounted) return;
      _title = title;
      _displayTitle = display;
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(_field.currentContext!).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool reset = false}) async {
    if (_loading) return;
    if (reset && ((widget.edited && !_restored) || _controller.text != _initial)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          content: const Text('删除本章正文修改并恢复原文？'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('恢复')),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    final messages = ScaffoldMessenger.of(_field.currentContext!);
    messages.clearSnackBars();
    setState(() => _loading = true);
    try {
      if (reset) {
        final restored = await widget.reset();
        if (!mounted) return;
        _load(restored);
        setState(() {
          _loading = false;
          _restored = true;
        });
        return;
      }
      final changed = _controller.text != _initial || (!widget.saveOnExit && !_restored);
      final save = changed || _title != widget.title;
      if (save) await widget.save(_title, changed ? _body : null);
      if (mounted) Navigator.pop(context, save || _restored);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      messages.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_loading && !widget.saveOnExit && !_restored,
    onPopInvokedWithResult: (popped, _) {
      if (popped || _loading) return;
      if (!widget.saveOnExit) {
        Navigator.pop(context, _restored);
      } else {
        _save();
      }
    },
    child: ScaffoldMessenger(child: Scaffold(
      backgroundColor: Theme.of(context).popupMenuTheme.color,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        primary: false,
        elevation: 0,
        title: InkWell(onTap: _loading ? null : _rename,
            child: Text(_displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
        actions: [
          IconButton(tooltip: context.label('action_save', '保存'), onPressed: _loading ? null : () => _save(),
              icon: const ImageIcon(AssetImage('assets/navigation/save.png'))),
          readerMenuButton<String>(
            tooltip: context.label('more_options', '更多'),
            enabled: !_loading,
            alignToButton: true,
            onSelected: (key) async {
              if (key == 'reset') {
                await _save(reset: true);
              } else {
                await Clipboard.setData(ClipboardData(text: '$_displayTitle\n${_controller.text}'));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'reset', child: Text(context.label('reset', '重置'))),
              PopupMenuItem(value: 'copy', child: Text(context.label('copy_all', '拷贝所有'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 12, 4, 9),
            child: TextField(
              key: _field,
              controller: _controller,
              inputFormatters: [TextInputFormatter.withFunction(_trackIndents)],
              scrollController: _scroll,
              readOnly: _loading,
              autofillHints: null,
              minLines: null,
              maxLines: null,
              expands: true,
              keyboardType: TextInputType.multiline,
              style: _style,
              strutStyle: StrutStyle.disabled,
              decoration: const InputDecoration(
                isCollapsed: true,
                contentPadding: EdgeInsetsDirectional.fromSTEB(8, 0, 5, 3),
              ),
              textAlignVertical: TextAlignVertical.top,
            ),
          ),
          if (_loading) const Center(child: CircularProgressIndicator()),
        ]),
      ),
    )),
  );
}
