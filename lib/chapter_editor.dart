import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'package:flutter/services.dart';

class ChapterEditorPanel extends StatefulWidget {
  const ChapterEditorPanel({
    super.key,
    required this.title,
    required this.body,
    required this.offset,
    required this.edited,
    required this.save,
  });

  final String title, body;
  final int offset;
  final bool edited;
  final Future<void> Function(String title, String? body) save;

  @override
  State<ChapterEditorPanel> createState() => _ChapterEditorState();
}

class _ChapterEditorState extends State<ChapterEditorPanel> {
  late final _controller = TextEditingController(text: widget.body);
  final _scroll = ScrollController();
  final _field = GlobalKey();
  late String _title = widget.title;
  bool _loading = false;
  static const _style = TextStyle(fontSize: 18, height: ui.kTextHeightNone, letterSpacing: 0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final field = _field.currentContext!;
      final painter = TextPainter(
        text: TextSpan(text: widget.body, style: _style),
        textDirection: Directionality.of(field),
        textScaler: MediaQuery.textScalerOf(field),
      )..layout(maxWidth: field.size!.width - 16);
      final offset = widget.offset.clamp(0, widget.body.length);
      final top = painter.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
      painter.dispose();
      _scroll.jumpTo(top.clamp(0.0, _scroll.position.maxScrollExtent));
    });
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
        title: const Text('编辑章节标题'),
        content: TextFormField(initialValue: name, autofocus: true, onChanged: (value) => name = value),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, name.trim()), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      ),
    );
    if (mounted && title != null && title.isNotEmpty) setState(() => _title = title);
  }

  Future<void> _save({bool reset = false}) async {
    if (_loading) return;
    if (reset) {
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
    setState(() => _loading = true);
    try {
      await widget.save(reset ? widget.title : _title, reset ? null : _controller.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_loading,
    child: Scaffold(
      appBar: AppBar(
        title: InkWell(onTap: _loading ? null : _rename, child: Text(_title)),
        actions: [
          IconButton(tooltip: context.label('action_save', '保存'), onPressed: _loading ? null : () => _save(), icon: const Icon(Icons.save)),
          PopupMenuButton<String>(
            tooltip: context.label('more_options', '更多'),
            enabled: !_loading,
            onSelected: (key) async {
              if (key == 'reset') {
                await _save(reset: true);
              } else {
                await Clipboard.setData(ClipboardData(text: '$_title\n${_controller.text}'));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'reset', enabled: widget.edited, child: const Text('重置')),
              const PopupMenuItem(value: 'copy', child: Text('复制全文')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 16, 4, 9),
            child: TextField(
              key: _field,
              controller: _controller,
              scrollController: _scroll,
              readOnly: _loading,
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
    ),
  );
}
