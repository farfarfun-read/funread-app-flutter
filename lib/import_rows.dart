import 'dart:convert';

import 'package:flutter/material.dart';

import 'api.dart' show importKind;
import 'app_labels.dart';
import 'reader_theme.dart' show readerMenuButton, readerMenuOption, ruleInput;
import 'selection_bar.dart' show selectionCount;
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
  bool get replacement => widget.kind == 'replaceRule';
  String get group => replacement ? 'group' : rss ? 'sourceGroup' : 'bookSourceGroup';
  String get detail => switch (widget.kind) {
    'bookSource' => 'bookSourceUrl', 'rssSource' => 'sourceUrl', 'replaceRule' => 'pattern',
    'txtRule' => 'rule', 'dictRule' => 'showRule', 'theme' => 'primaryColor', _ => 'url',
  };
  Map? old(Map row) => widget.previous[importIdentity(widget.kind, row)];
  bool newer(Map row) {
    final base = old(row);
    if (base == null) return false;
    if (replacement) {
      return row['pattern'] != base['pattern'] || (row['replacement'] ?? '') != (base['replacement'] ?? '') ||
          row['scope'] != base['scope'] ||
          (row['isRegex'] != false && row['isRegex'] != 0) != (base['isRegex'] != false && base['isRegex'] != 0);
    }
    if (widget.kind == 'theme') {
      return (row['isNightTheme'] == true) != (base['isNightTheme'] == true) ||
          (row['bottomBackground'] ?? row['backgroundColor']) != (base['bottomBackground'] ?? base['backgroundColor']) ||
          ['primaryColor', 'accentColor', 'backgroundColor'].any((key) => row[key] != base[key]);
    }
    final incoming = row['lastUpdateTime'];
    final local = base['lastUpdateTime'] ?? 0;
    return (source || widget.kind == 'httpTts') && incoming is int && local is int && incoming > local;
  }

  final edits = <Map, Map>{};
  static final _placeholder = RegExp(r'\{\{(?:key|page|speakText|speakSpeed)\}\}');
  static final _script = RegExp(r'@js:|<js>|\{\{|jsLib|loginCheckJs|payAction|javascript:', caseSensitive: false);
  late final scripted = widget.rows.any((row) => _script.hasMatch(row.toString().replaceAll(_placeholder, '')));
  late final selected = {for (final row in widget.rows) if (old(row) == null || !replacement && newer(row)) row};
  late final keep = {for (final key in importOptions.keys) key: widget.options[key] == true};
  String target = '';
  bool append = false;
  bool _saving = false;
  bool _groupOpen = false;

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
    if (!source && !replacement) return edits[row] ?? row;
    final base = old(row);
    final result = {
      ...(edits[row] ?? row),
      if (source && base != null) ...{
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
    final theme = Theme.of(context);
    final accent = theme.textButtonTheme.style?.foregroundColor?.resolve({}) ?? theme.colorScheme.primary;
    final groups = widget.previous.values.map((row) => row[group]).whereType<String>()
        .expand((text) => text.split(RegExp('[,;，；]'))).map((g) => g.trim()).where((g) => g.isNotEmpty).toSet();
    setState(() => _groupOpen = true);
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (dialog) => StatefulBuilder(builder: (_, update) => AlertDialog(
        backgroundColor: Theme.of(context).popupMenuTheme.color,
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titlePadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        actionsPadding: const EdgeInsets.only(right: 12, bottom: 4),
        buttonPadding: EdgeInsets.zero,
        title: Text(context.label('diy_edit_source_group', '输入自定义源分组名称')),
        content: SizedBox(width: 432, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          MergeSemantics(child: InkWell(onTap: () => update(() => add = !add),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.label('add_group', '添加分组'), style: const TextStyle(fontSize: 14, height: 19 / 14)),
                Text(context.label('custom_group_summary', '关闭替换分组/开启添加分组'),
                  style: TextStyle(fontSize: 14, height: 19 / 14, color: theme.colorScheme.onSurface.withValues(alpha: .65))),
              ])),
              Switch(value: add, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (v) => update(() => add = v)),
            ])),
          )),
          Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 0), child: Autocomplete<String>(
            initialValue: TextEditingValue(text: target),
            optionsMaxHeight: 180,
            optionsBuilder: (input) => groups.where((g) => g.contains(input.text.trim())),
            onSelected: (group) => value = group,
            fieldViewBuilder: (_, controller, focus, submit) => TextFormField(
              controller: controller, focusNode: focus,
              cursorColor: accent, style: const TextStyle(fontSize: 18),
              decoration: ruleInput(context.label('group_name', '分组名称'), accent).copyWith(
                contentPadding: const EdgeInsets.only(top: 10),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent))),
              onChanged: (v) => value = v.trim(), onFieldSubmitted: (_) => submit(),
            ),
          )),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      )),
    );
    if (!mounted) return;
    setState(() {
      _groupOpen = false;
      if (ok == true) { target = value; append = add; }
    });
  }

  Future<void> _edit(Map row) async {
    final theme = Theme.of(context);
    await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: CodeEditorPanel(
        code: const JsonEncoder.withIndent('  ').convert(edits[row] ?? row),
        save: (text) async {
          final value = jsonDecode(text);
          if (value is! Map || importIdentity(widget.kind, value) != importIdentity(widget.kind, row)) {
            throw const FormatException('预览时不可更改来源地址或规则标识');
          }
          if (!source && importKind(value.keys.cast<String>().toList()) != widget.kind) {
            throw const FormatException('不可更改导入类型');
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

  Widget _row(Map row) {
    final checked = selected.contains(row);
    final item = edits[row] ?? row;
    final label = (draft(row)[name] ?? row[detail] ?? '').toString();
    final suffix = replacement && (item[group] ?? '').toString().trim().isNotEmpty ? '(${item[group]})' : '';
    final state = old(row) == null ? '新增' : newer(row) ? '更新' : '已有';
    final style = TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .65),
      fontSize: 14, letterSpacing: 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 3, 20, 3),
      child: Row(children: [
        Expanded(child: MergeSemantics(child: InkWell(
          onTap: () => toggle([row]),
          child: Row(children: [
            SizedBox(width: 32, child: Checkbox(value: checked, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                activeColor: Theme.of(context).textButtonTheme.style?.foregroundColor?.resolve({}),
                onChanged: (_) => toggle([row]))),
            Flexible(child: Text('$label$suffix', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, letterSpacing: 0))),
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
    final warning = count > 0 || scripted || edits.isNotEmpty;
    final title = switch (widget.kind) {
      'bookSource' => context.label('import_book_source', '导入书源'),
      'rssSource' => context.label('import_rss_source', '导入订阅源'),
      'replaceRule' => context.label('import_replace_rule', '导入替换规则'),
      'txtRule' => context.label('import_txt_toc_rule', '导入 TXT 目录规则'),
      'dictRule' => context.label('import_dict_rule', '导入字典规则'),
      'httpTts' => context.label('import_tts', '导入 TTS'),
      'theme' => context.label('import_theme', '导入主题'),
      _ => throw const FormatException('未知配置类型'),
    };
    final button = TextButton.styleFrom(
      padding: EdgeInsets.symmetric(horizontal: widget.rows.length >= 100 ? 10 : 12, vertical: 10),
      minimumSize: const Size(48, 44), textStyle: const TextStyle(fontSize: 14, letterSpacing: 0),
    );
    final panel = Scaffold(
      primary: false,
      backgroundColor: Theme.of(context).popupMenuTheme.color,
      appBar: AppBar(
        primary: false,
        elevation: 0,
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Padding(padding: const EdgeInsetsDirectional.only(start: 16),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(title, maxLines: 1))),
        actions: [
          if (source || replacement)
            TextButton(onPressed: _group, child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .32),
              child: Text(target.isEmpty ? context.label('diy_source_group', '自定义源分组') : "${append ? '+' : ''}【$target】",
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).appBarTheme.foregroundColor)),
            )),
          if (source) SizedBox(width: 40, child: readerMenuButton<String>(
            tooltip: context.label('more_options', '更多'),
            alignToButton: true,
            onSelected: (key) {
              if (keep.containsKey(key)) {
                setState(() => keep[key] = !keep[key]!);
              } else {
                toggle(widget.rows.where((row) => key == 'new' ? old(row) == null : newer(row)));
              }
            },
            itemBuilder: (_) => [
              if (!rss) ...[
                PopupMenuItem(value: 'new', child: Text(context.label('select_new_source', '选中新增源'))),
                PopupMenuItem(value: 'update', child: Text(context.label('select_update_source', '选中更新源'))),
              ],
              for (final entry in importOptions.entries)
                readerMenuOption(Theme.of(context).popupMenuTheme.textStyle?.color ?? Theme.of(context).colorScheme.onSurface,
                    entry.key, context.label(entry.value.$1, entry.value.$2),
                    checked: keep[entry.key], checkColor: Theme.of(context).hintColor),
            ],
          )),
        ]),
      body: SafeArea(child: Column(children: [
        if (warning) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text(
          '请确认来源可信。${count > 0 ? '将覆盖 $count 项。' : ''}',
          style: Theme.of(context).textTheme.bodySmall,
        )),
        Expanded(child: ListView.builder(
          itemCount: widget.rows.length,
          itemBuilder: (_, i) => _row(widget.rows[i]),
        )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(child: Align(alignment: Alignment.centerLeft, child: TextButton(
                style: button, onPressed: () => toggle(widget.rows),
                child: Text(selectionCount(context, selected.length, widget.rows.length))))),
              TextButton(style: button, onPressed: () => Navigator.pop(context),
                child: Text(context.label('cancel', '取消'), style: TextStyle(color: Theme.of(context).textTheme.bodySmall?.color))),
              TextButton(style: button, onPressed: selected.isEmpty || _saving ? null : _submit,
                child: Text(context.label('ok', '确认'))),
            ],
          ),
        ),
      ])),
    );
    final content = PopScope(canPop: !_saving, child: Stack(children: [
      panel,
      if (_groupOpen && widget.options['themeMode'] != '3')
        const ModalBarrier(dismissible: false, color: Color(0x99000000)),
      if (_saving) ...[
        const ModalBarrier(dismissible: false, color: Colors.black38),
        const Center(child: CircularProgressIndicator(semanticsLabel: '正在保存来源')),
      ],
    ]));
    return Dialog(
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: SizedBox(width: double.infinity, height: 104 + 54.0 * widget.rows.length +
          (warning ? 28 : 0) + (MediaQuery.textScalerOf(context).scale(14) > 14 ? 64 : 0),
          child: content),
    );
  }
}
