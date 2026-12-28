import 'dart:convert';

import 'package:flutter/material.dart';

class GroupCover extends StatelessWidget {
  const GroupCover(this.data, {super.key});
  final String? data;

  @override
  Widget build(BuildContext context) {
    final value = data;
    final fallback = Icon(Icons.folder, size: 56, color: Theme.of(context).colorScheme.primary);
    const prefix = 'data:image/png;base64,';
    if (value == null || !value.startsWith(prefix) || value.length > 2 << 20) return fallback;
    try {
      return Image.memory(base64Decode(value.substring(prefix.length)), fit: BoxFit.cover,
          cacheWidth: 240, cacheHeight: 336, errorBuilder: (_, _, _) => fallback);
    } on FormatException {
      return fallback;
    }
  }
}

class GroupEditPanel extends StatefulWidget {
  const GroupEditPanel({super.key, required this.group, required this.sorts, required this.canDelete,
    required this.pick, required this.save});

  final Map? group;
  final List<String> sorts;
  final bool canDelete;
  final Future<String?> Function() pick;
  final Future<void> Function(String, int, bool, String?) save;

  @override
  State<GroupEditPanel> createState() => _GroupEditState();
}

class _GroupEditState extends State<GroupEditPanel> {
  late String _name = widget.group?['groupName'] ?? '';
  late String? _cover = widget.group?['cover'];
  late int _sort = widget.group?['bookSort'] ?? -1;
  late bool _refresh = widget.group?['enableRefresh'] != 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_sort < -1 || _sort >= widget.sorts.length) _sort = -1;
  }

  Future<void> _apply(bool save) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (save) {
        await widget.save(_name.trim(), _sort, _refresh, _cover);
        if (mounted) Navigator.pop(context, false);
      } else {
        _cover = await widget.pick() ?? _cover;
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(widget.group == null ? '新建分组' : '编辑分组'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(
          initialValue: _name, autofocus: true, readOnly: _busy,
          onChanged: (s) => _name = s, decoration: const InputDecoration(labelText: '分组名称'),
        ),
        DropdownButton<int>(
          isExpanded: true, value: _sort,
          items: [
            const DropdownMenuItem(value: -1, child: Text('跟随书架排序', overflow: TextOverflow.ellipsis)),
            for (final (i, label) in widget.sorts.indexed) DropdownMenuItem(value: i, child: Text(label)),
          ],
          onChanged: _busy ? null : (v) => setState(() => _sort = v ?? -1),
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('允许下拉更新'), value: _refresh,
            onChanged: _busy ? null : (v) => setState(() => _refresh = v)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: SizedBox(width: 40, height: 56, child: FittedBox(fit: BoxFit.contain, child: GroupCover(_cover))),
          title: const Text('分组封面'), onTap: _busy ? null : () => _apply(false),
          trailing: _cover == null ? null : IconButton(tooltip: '清除封面', icon: const Icon(Icons.clear),
            onPressed: _busy ? null : () => setState(() => _cover = null)),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        if (widget.canDelete)
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context, true), child: const Text('删除')),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('取消')),
        TextButton(onPressed: _busy ? null : () => _apply(true), child: const Text('确定')),
      ],
    ),
  );
}
