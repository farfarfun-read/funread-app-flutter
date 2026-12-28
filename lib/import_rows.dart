import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_labels.dart';

const importOptions = {
  'importKeepName': ('keep_original_name', '保留原名称'),
  'importKeepGroup': ('keep_group', '保留分组'),
  'importKeepEnable': ('keep_enable', '保留启用状态'),
};

String? importIdentity(String kind, Map row) {
  final field = switch (kind) {
    'bookSource' => 'bookSourceUrl', 'rssSource' => 'sourceUrl', 'theme' => 'themeName',
    'dictRule' => 'name', _ => 'id',
  };
  final value = row[field];
  if (field != 'id') {
    if (value is! String || value.isEmpty) throw const FormatException('缺少名称或来源地址');
    return value;
  }
  if (value == null) return null;
  final id = value is int ? value : value is String ? int.tryParse(value, radix: 10) : null;
  if (id == null) throw const FormatException('无效的规则编号');
  return id.toString();
}

class ImportRowsPanel extends StatefulWidget {
  const ImportRowsPanel({super.key, required this.kind, required this.rows, required this.previous,
    required this.options});

  final String kind;
  final List<Map> rows;
  final Map<String, Map> previous;
  final Map options;

  @override
  State<ImportRowsPanel> createState() => _ImportRowsState();
}

class _ImportRowsState extends State<ImportRowsPanel> {
  bool get source => widget.kind == 'bookSource' || widget.kind == 'rssSource';
  bool get rss => widget.kind == 'rssSource';
  String get name => switch (widget.kind) {
    'theme' => 'themeName', 'bookSource' => 'bookSourceName', 'rssSource' => 'sourceName', _ => 'name',
  };
  String get group => rss ? 'sourceGroup' : 'bookSourceGroup';
  String get detail => switch (widget.kind) {
    'bookSource' => 'bookSourceUrl', 'rssSource' => 'sourceUrl', 'replaceRule' => 'pattern',
    'txtRule' => 'rule', 'dictRule' => 'showRule', 'theme' => 'primaryColor', _ => 'url',
  };
  Map? old(Map row) => widget.previous[importIdentity(widget.kind, row)];
  late final selected = {for (final row in widget.rows) if (old(row) == null) row};
  late final keep = {for (final key in importOptions.keys) key: widget.options[key] == true};
  String target = '';
  bool append = true;

  void toggle(Iterable<Map> rows) => setState(() {
    if (rows.every(selected.contains)) {
      selected.removeAll(rows);
    } else {
      selected.addAll(rows);
    }
  });

  Map draft(Map row) {
    if (!source) return row;
    final base = old(row);
    final result = {
      ...row,
      if (base != null) ...{
        'customOrder': base['customOrder'],
        if (keep['importKeepName']!) name: base[name],
        if (keep['importKeepGroup']!) group: base[group],
        if (keep['importKeepEnable']!) ...{
          'enabled': base['enabled'],
          if (!rss) 'enabledExplore': base['enabledExplore'],
        },
      },
    };
    if (target.isNotEmpty) {
      final groups = {if (append) ...((result[group] as String?) ?? '').split(RegExp('[,;，；]')).map((g) => g.trim()), target};
      result[group] = groups.where((g) => g.trim().isNotEmpty).join(',');
    }
    return result;
  }

  Future<void> _group() async {
    var value = target, add = append;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (_, update) => AlertDialog(
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(initialValue: value, decoration: const InputDecoration(labelText: '分组名称'),
            onChanged: (v) => value = v.trim()),
          CheckboxListTile(value: add, title: const Text('追加到原分组'), onChanged: (v) => update(() => add = v!)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('确定')),
        ],
      )),
    );
    if (mounted && ok == true) setState(() { target = value; append = add; });
  }

  @override
  Widget build(BuildContext context) {
    final count = selected.where((row) => old(row) != null).length;
    final title = const {
      'bookSource': '书源', 'rssSource': '订阅源', 'replaceRule': '替换规则', 'txtRule': 'TXT 目录规则',
      'dictRule': '词典', 'httpTts': '在线朗读', 'theme': '主题',
    }[widget.kind];
    return Scaffold(
      appBar: AppBar(title: Text('导入$title'), actions: [
        if (source) ...[
          IconButton(icon: const Icon(Icons.folder_outlined), tooltip: context.label('group', '分组'), onPressed: _group),
          PopupMenuButton<String>(
            tooltip: context.label('more_options', '更多'),
            onSelected: (key) {
              if (keep.containsKey(key)) {
                setState(() => keep[key] = !keep[key]!);
              } else {
                toggle(widget.rows.where((row) => (old(row) == null) == (key == 'new')));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'new', child: Text(context.label('select_new_source', '选择新增'))),
              PopupMenuItem(value: 'update', child: Text(context.label('select_update_source', '选择更新'))),
              for (final entry in importOptions.entries)
                CheckedPopupMenuItem(value: entry.key, checked: keep[entry.key]!,
                  child: Text(context.label(entry.value.$1, entry.value.$2))),
            ],
          ),
        ],
      ]),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Text(
          '${widget.kind == 'theme' ? '' : '规则可能包含脚本，'}请确认来源可信。已选 ${selected.length}/${widget.rows.length}，将覆盖 $count 项。'
          '${target.isEmpty ? '' : '\n${append ? '追加' : '替换'}分组：$target'}')),
        Expanded(child: ListView.builder(
          itemCount: widget.rows.length,
          itemBuilder: (_, i) {
            final row = widget.rows[i];
            return CheckboxListTile(
              value: selected.contains(row),
              onChanged: (_) => toggle([row]),
              title: Text((row[name] ?? row[detail] ?? title).toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${old(row) == null ? '新增' : '更新'}  ${row[detail] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
              secondary: IconButton(icon: const Icon(Icons.visibility_outlined), tooltip: context.label('open', '查看'),
                onPressed: () => showDialog<void>(context: context, builder: (_) => AlertDialog(
                  scrollable: true, content: SelectableText(const JsonEncoder.withIndent('  ').convert(draft(row))),
                ))),
            );
          },
        )),
        OverflowBar(children: [
          TextButton(onPressed: () => toggle(widget.rows), child: Text(selected.length == widget.rows.length
              ? context.label('un_select_all', '取消全选') : context.label('select_all', '全选'))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.label('cancel', '取消'))),
          FilledButton(onPressed: selected.isEmpty ? null : () {
            final rows = <List<Map?>>[for (final row in widget.rows) if (selected.contains(row)) [old(row), draft(row)]];
            Navigator.pop(context, (rows, keep));
          }, child: Text(count == 0 ? '仅新增' : '允许覆盖')),
        ]),
      ])),
    );
  }
}
