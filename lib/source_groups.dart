import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_labels.dart';
import 'reader_theme.dart';

// Android uses ArrayAdapter for both group names and network import history.
Iterable<String> sourceSuggestions(Iterable<String> values, String text) {
  if (text.isEmpty) return values;
  final prefix = text.toLowerCase();
  return values.where((value) {
    final name = value.toLowerCase();
    return name.startsWith(prefix) || name.split(' ').any((word) => word.startsWith(prefix));
  });
}

Future<void> showSourceGroups(BuildContext context, Library db, String table, Map colors) =>
    readerDialog<void>(
      context: context,
      builder: (_) => FractionallySizedBox(
        widthFactor: .9,
        heightFactor: .9,
        child: Dialog(
          constraints: const BoxConstraints.expand(),
          insetPadding: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(),
          child: ReaderTheme(config: colors, child: ScaffoldMessenger(
            child: SourceGroupsPanel(db: db, table: table, colors: colors),
          )),
        ),
      ),
    );

Future<String?> sourceGroupInput(BuildContext context, Map colors, String title, {
  String initial = '', List<String>? suggestions,
}) {
  var value = initial;
  final decoration = InputDecoration(hintText: context.label('group_name', '分组名称'));
  return readerDialog<String>(
    context: context,
    builder: (dialog) => readerAlert(
      colors, title, suggestions == null
          ? TextFormField(initialValue: initial, autofocus: true, decoration: decoration, onChanged: (v) => value = v)
          : Autocomplete<String>(
              optionsMaxHeight: 180,
              optionsBuilder: (input) => sourceSuggestions(suggestions, input.text),
              onSelected: (name) => value = name,
              fieldViewBuilder: (_, controller, focus, submit) => TextField(
                controller: controller, focusNode: focus, autofocus: true,
                decoration: decoration,
                onChanged: (text) => value = text,
                onSubmitted: (_) => submit(),
              ),
            ),
      [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: () {
          FocusScope.of(dialog).unfocus();
          Navigator.pop(dialog, value.trim());
        }, child: Text(context.label('dialog_confirm', '确定'))),
      ],
      fullWidth: true,
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    ),
  );
}

class SourceGroupsPanel extends StatefulWidget {
  const SourceGroupsPanel({super.key, required this.db, required this.table, required this.colors});
  final Library db;
  final String table;
  final Map colors;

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
    if (_busy) return;
    final next = remove ? '' : await sourceGroupInput(context, widget.colors, old.isEmpty
        ? context.label('add_group', '添加分组') : context.label('group_edit', '编辑分组'), initial: old);
    if (!mounted || next == null || next == old) return;
    setState(() => _busy = true);
    try {
      // Removing a label leaves the source or replacement rule and its other labels intact.
      await widget.db.renameSourceGroup(widget.table, old, next);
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
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final text = TextStyle(color: Color(colors['text']), fontSize: 14);
    Widget action(String label, VoidCallback onTap) => Semantics(
      button: true,
      child: InkWell(onTap: _busy ? null : onTap,
        child: Padding(padding: const EdgeInsets.all(8), child: Text(label, style: text))),
    );
    return Scaffold(
      backgroundColor: Color(colors['background']),
      appBar: AppBar(
        primary: false,
        automaticallyImplyLeading: false,
        title: Text(context.label('group_manage', '分组管理')),
        actions: [
          IconButton(tooltip: context.label('add_group', '添加分组'), icon: const Icon(Icons.add),
            onPressed: _busy ? null : () => _edit('')),
        ],
      ),
      body: FutureBuilder<List<String>>(
        future: _names,
        builder: (_, snapshot) {
          if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
          if (!snapshot.hasData) return const SizedBox.shrink();
          final names = snapshot.requireData;
          return ListView.separated(
            itemCount: names.length,
            padding: EdgeInsets.zero,
            separatorBuilder: (_, _) => const ReaderDivider(),
            itemBuilder: (context, i) => Padding(
              key: ValueKey(names[i]),
              padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 20, 8),
              child: Row(children: [
                Expanded(child: Text(names[i], style: text)),
                action(context.label('edit', '编辑'), () => _edit(names[i])),
                action(context.label('delete', '删除'), () => _edit(names[i], remove: true)),
              ]),
            ),
          );
        },
      ),
      bottomNavigationBar: widget.table != 'rssSources' ? null : Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.label('ok', '确认'))),
        ]),
      ),
    );
  }
}
