import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'source_fields.dart' show CodeEditorPanel;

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
    required this.options, this.saveSources});

  final String kind;
  final List<Map> rows;
  final Map<String, Map> previous;
  final Map options;
  final Future<void> Function(List<List<Map?>>)? saveSources;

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
  bool newer(Map row) {
    final base = old(row);
    final incoming = row['lastUpdateTime'];
    final local = base?['lastUpdateTime'] ?? 0;
    return source && base != null && incoming is int && local is int && incoming > local;
  }

  final edits = <Map, Map>{};
  late final selected = {for (final row in widget.rows) if (old(row) == null) row};
  late final keep = {for (final key in importOptions.keys) key: widget.options[key] == true};
  String target = '';
  bool append = true;
  bool _saving = false;

  Future<void> _submit() async {
    if (_saving || selected.isEmpty) return;
    final rows = <List<Map?>>[for (final row in widget.rows) if (selected.contains(row)) [old(row), draft(row)]];
    final save = widget.saveSources;
    if (save != null) {
      setState(() => _saving = true);
      try {
        await save(rows);
      } catch (error) {
        if (!mounted) return;
        setState(() => _saving = false);
        final reason = error is FormatException ? error.message : '保存失败，请重试';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
        return;
      }
    }
    if (mounted) Navigator.pop(context, (rows, keep));
  }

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
      ...(edits[row] ?? row),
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

  Future<void> _edit(Map row) async {
    final theme = Theme.of(context);
    await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: CodeEditorPanel(
        code: const JsonEncoder.withIndent('  ').convert(edits[row] ?? row),
        save: (text) async {
          final value = jsonDecode(text);
          if (value is! Map || value[detail] != row[detail]) {
            throw const FormatException('预览时不可更改来源地址');
          }
          if (value[name] is! String || value[name].trim().isEmpty ||
              value[group] != null && value[group] is! String) {
            throw const FormatException('请检查来源名称和分组');
          }
          if (mounted) setState(() => edits[row] = value);
        },
      )),
    ));
  }

  Widget _sourceRow(Map row) {
    final checked = selected.contains(row);
    final state = old(row) == null ? '新增' : newer(row) ? '更新' : '已有';
    final style = TextStyle(color: Theme.of(context).textTheme.bodySmall?.color, fontSize: 14);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 4),
      child: Row(children: [
        Expanded(child: MergeSemantics(child: InkWell(
          onTap: () => toggle([row]),
          child: Row(children: [
            SizedBox(width: 32, child: Checkbox(value: checked, onChanged: (_) => toggle([row]))),
            Flexible(child: Text(draft(row)[name], maxLines: 1, overflow: TextOverflow.ellipsis)),
            Padding(padding: const EdgeInsets.all(8), child: Text(state, style: style)),
          ]),
        ))),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.all(8)),
          onPressed: () => _edit(row), child: Text(context.label('open', '打开'), style: style),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = selected.where((row) => old(row) != null).length;
    final title = const {
      'bookSource': '书源', 'rssSource': '订阅源', 'replaceRule': '替换规则', 'txtRule': 'TXT 目录规则',
      'dictRule': '词典', 'httpTts': '在线朗读', 'theme': '主题',
    }[widget.kind];
    final all = selected.length == widget.rows.length;
    final select = all ? context.label('un_select_all', '取消全选') : context.label('select_all', '全选');
    final panel = Scaffold(
      primary: !source,
      appBar: AppBar(
        primary: !source,
        automaticallyImplyLeading: !source,
        title: Text(source ? context.label(rss ? 'import_rss_source' : 'import_book_source', '导入$title') : '导入$title'),
        actions: [
        if (source) ...[
          IconButton(icon: const Icon(Icons.folder_outlined), tooltip: context.label('group', '分组'), onPressed: _group),
          PopupMenuButton<String>(
            tooltip: context.label('more_options', '更多'),
            onSelected: (key) {
              if (keep.containsKey(key)) {
                setState(() => keep[key] = !keep[key]!);
              } else {
                toggle(widget.rows.where((row) => key == 'new' ? old(row) == null : newer(row)));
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
        if (source)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text(
            '请确认来源可信。${count > 0 ? '将覆盖 $count 项。' : ''}'
            '${target.isEmpty ? '' : '\n${append ? '追加' : '替换'}分组：$target'}',
            style: Theme.of(context).textTheme.bodySmall,
          ))
        else Padding(padding: const EdgeInsets.all(12), child: Text(
          '${widget.kind == 'theme' ? '' : '规则可能包含脚本，'}请确认来源可信。已选 ${selected.length}/${widget.rows.length}，将覆盖 $count 项。'
          '${target.isEmpty ? '' : '\n${append ? '追加' : '替换'}分组：$target'}')),
        Expanded(child: ListView.builder(
          itemCount: widget.rows.length,
          itemBuilder: (_, i) {
            final row = widget.rows[i];
            if (source) return _sourceRow(row);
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
        Padding(
          padding: EdgeInsets.symmetric(horizontal: source ? 12 : 0),
          child: SizedBox(width: double.infinity, child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(onPressed: () => toggle(widget.rows),
                child: Text(source ? '$select（${selected.length}/${widget.rows.length}）' : select)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(context.label('cancel', '取消'))),
                if (source)
                  TextButton(onPressed: selected.isEmpty || _saving ? null : _submit, child: Text(context.label('ok', '确认')))
                else
                  FilledButton(style: FilledButton.styleFrom(backgroundColor: Theme.of(context).primaryColor),
                    onPressed: selected.isEmpty || _saving ? null : _submit, child: Text(count == 0 ? '仅新增' : '允许覆盖')),
              ]),
            ],
          )),
        ),
      ])),
    );
    final content = PopScope(canPop: !_saving, child: Stack(children: [
      panel,
      if (_saving) ...[
        const ModalBarrier(dismissible: false, color: Colors.black38),
        const Center(child: CircularProgressIndicator(semanticsLabel: '正在保存来源')),
      ],
    ]));
    if (!source) return content;
    return Dialog(
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: SizedBox(width: double.infinity, height: 136 + 56.0 * widget.rows.length +
          (target.isEmpty ? 0 : 24) + (MediaQuery.textScalerOf(context).scale(14) > 14 ? 64 : 0),
          child: content),
    );
  }
}
