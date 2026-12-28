import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_labels.dart';

class SourceGroupsPanel extends StatefulWidget {
  const SourceGroupsPanel({super.key, required this.db, required this.table});
  final Library db;
  final String table;

  @override
  State<SourceGroupsPanel> createState() => _SourceGroupsState();
}

class _SourceGroupsState extends State<SourceGroupsPanel> {
  late Future<List<String>> _names = widget.db.sourceGroups(widget.table);
  bool _busy = false;
  late final StreamSubscription<Set<String>> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.db.changes.listen((tables) {
      if (mounted && !_busy && tables.contains(widget.table)) {
        setState(() { _names = widget.db.sourceGroups(widget.table); });
      }
    });
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }


  Future<void> _edit(String old, {bool remove = false}) async {
    var name = old;
    final next = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(remove ? '删除分组' : old.isEmpty ? '新增分组' : '重命名'),
        content: remove ? Text('移除「$old」分组？保留组内项目及其他分组。') :
          TextFormField(initialValue: old, autofocus: true, onChanged: (value) => name = value,
            decoration: InputDecoration(labelText: '分组名称',
              helperText: old.isEmpty ? '所有未分组项目将归入此组' : '同名分组将合并', helperMaxLines: 2)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('cancel', '取消'))),
          TextButton(onPressed: () {
            if (remove || name.trim().isNotEmpty) Navigator.pop(dialog, remove ? '' : name.trim());
          }, child: Text(context.label('ok', '确定'))),
        ],
      ),
    );
    if (!mounted || next == null || next == old) return;
    setState(() => _busy = true);
    try {
      final count = await widget.db.renameSourceGroup(widget.table, old, next);
      if (!mounted) return;
      if (count == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没有符合条件的项目')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) {
        setState(() {
          _names = widget.db.sourceGroups(widget.table);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.label('change_group', '分组管理')), actions: [
      IconButton(tooltip: context.label('add_group', '新增分组'), icon: const Icon(Icons.add),
        onPressed: _busy ? null : () => _edit('')),
    ]),
    body: FutureBuilder<List<String>>(
      future: _names,
      builder: (_, snapshot) {
        if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final names = snapshot.requireData;
        if (names.isEmpty) return const Center(child: Text('暂无分组'));
        return ListView.builder(itemCount: names.length, itemBuilder: (_, i) => ListTile(
          title: Text(names[i]),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: context.label('edit', '编辑'), icon: const Icon(Icons.edit),
              onPressed: _busy ? null : () => _edit(names[i])),
            IconButton(tooltip: context.label('delete', '删除'), icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : () => _edit(names[i], remove: true)),
          ]),
        ));
      },
    ),
  );
}
