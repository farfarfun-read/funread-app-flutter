import 'dart:convert';

import 'package:flutter/material.dart';

import 'api.dart' show importKind, normalizeBookSource, replacementImportRow;
import 'app_labels.dart';
import 'reader_theme.dart' show readerMenuButton, ruleInput;
import 'search_scope.dart' show orderedSourceGroups;
import 'selection_bar.dart' show selectionCount;
import 'source_fields.dart' show CodeEditorPanel;
import 'source_groups.dart' show sourceSuggestions;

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
    required this.options, this.versions = const {}, this.onOptionChanged, this.saveSources});

  final String kind;
  final List<Map> rows;
  final Map<String, Map> previous;
  final Map<String, int> versions;
  final Map options;
  final void Function(String key, bool value)? onOptionChanged;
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
  Map? old(Map row) => widget.previous[importIdentity(widget.kind, row)];
  late final int _opened = DateTime.now().millisecondsSinceEpoch;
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
    if (!source && widget.kind != 'httpTts') return false;
    final raw = row['lastUpdateTime'];
    final stamp = raw is int ? raw : raw is String ? int.tryParse(raw, radix: 10) : null;
    final incoming = !source && stamp != null && stamp >= 1000000000000000 ? stamp ~/ 1000 : stamp;
    final local = widget.versions[importIdentity(widget.kind, row)] ?? base['lastUpdateTime'] ?? 0;
    return local is int && (incoming ?? (source ? 0 : _opened)) > local;
  }

  final edits = <Map, Map>{};
  static final _placeholder = RegExp(r'\{\{(?:key|page|speakText|speakSpeed)\}\}');
  static final _script = RegExp(r'@js:|<js>|\{\{|jsLib|loginCheckJs|payAction|javascript:', caseSensitive: false);
  bool _hasScript() => widget.rows.any((row) => _script.hasMatch((edits[row] ?? row).toString().replaceAll(_placeholder, '')));
  late bool scripted = _hasScript();
  late final selected = {for (final row in widget.rows) if (old(row) == null || !replacement && newer(row)) row};
  late final keep = {for (final key in importOptions.keys) key: widget.options[key] == true};
  String target = '';
  bool append = false;
  bool _saving = false;
  bool _groupOpen = false;

  Color get _secondary => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xb3ffffff) : const Color(0xa6000000);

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
      final groups = {if (append) ...((result[group] as String?) ?? '').split(RegExp('[,;，；]')).map((g) => g.trim()), target.trim()};
      result[group] = groups.where((g) => g.trim().isNotEmpty).join(',');
    }
    return result;
  }

  Future<void> _group() async {
    var value = '', add = false;
    final theme = Theme.of(context);
    final accent = theme.textButtonTheme.style?.foregroundColor?.resolve({}) ?? theme.colorScheme.primary;
    final action = TextButton.styleFrom(textStyle: const TextStyle(fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.w500));
    final groups = orderedSourceGroups(widget.previous.values.map((row) => {'bookSourceGroup': row[group]}));
    setState(() => _groupOpen = true);
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (dialog) => StatefulBuilder(builder: (_, update) => AlertDialog(
        backgroundColor: Theme.of(context).popupMenuTheme.color,
        elevation: 16,
        shadowColor: Colors.black87,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titleTextStyle: theme.textTheme.titleLarge?.copyWith(fontSize: 20, letterSpacing: 0, fontWeight: FontWeight.w500),
        titlePadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        actionsPadding: const EdgeInsets.only(right: 12, bottom: 4),
        buttonPadding: EdgeInsets.zero,
        title: Text(context.label('diy_edit_source_group', '输入自定义源分组名称')),
        content: SizedBox(width: 432, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          MergeSemantics(child: InkWell(onTap: () => update(() => add = !add),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.label('add_group', '添加分组'), style: const TextStyle(fontSize: 14, height: 22 / 14)),
                Text(context.label('custom_group_summary', '关闭替换分组/开启添加分组'),
                  style: TextStyle(fontSize: 14, height: 22 / 14, color: _secondary)),
              ])),
              Transform.scale(scale: .9, alignment: AlignmentDirectional.centerEnd,
                child: Switch(value: add, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  inactiveThumbColor: theme.brightness == Brightness.light ? const Color(0xfff5f5f5) : null,
                  inactiveTrackColor: theme.brightness == Brightness.light ? const Color(0x42000000) : null,
                  onChanged: (v) => update(() => add = v))),
            ])),
          )),
          Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 0), child: Autocomplete<String>(
            optionsMaxHeight: 180,
            optionsBuilder: (input) => sourceSuggestions(groups, input.text),
            onSelected: (group) => value = group,
            fieldViewBuilder: (_, controller, focus, submit) => TextFormField(
              controller: controller, focusNode: focus,
              cursorColor: accent, style: const TextStyle(fontSize: 18),
              decoration: ruleInput(context.label('group_name', '分组名称'), accent).copyWith(
                alignLabelWithHint: true,
                contentPadding: const EdgeInsets.only(top: 10),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent))),
              onChanged: (v) => value = v, onFieldSubmitted: (_) => submit(),
            ),
          )),
        ]))),
        actions: [
          TextButton(style: action, onPressed: () => Navigator.pop(dialog),
            child: Text(replacement ? context.label('no', '否') : context.label('dialog_cancel', '取消'))),
          TextButton(style: action, onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      )),
    );
    if (!mounted) return;
    setState(() {
      _groupOpen = false;
      if (ok == true) { target = value.trim().isEmpty ? '' : value; append = add; }
    });
  }

  Future<void> _edit(Map row) async {
    final theme = Theme.of(context);
    await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: CodeEditorPanel(
        code: const JsonEncoder.withIndent('  ').convert(edits[row] ?? row),
        save: (text) async {
          final parsed = jsonDecode(text);
          final value = parsed is! Map ? parsed : switch (widget.kind) {
            'bookSource' => normalizeBookSource(parsed),
            'replaceRule' => replacementImportRow(parsed),
            _ => parsed,
          };
          if (value is! Map || importIdentity(widget.kind, value) != importIdentity(widget.kind, row)) {
            throw const FormatException('预览时不可更改来源地址或规则标识');
          }
          if (!source && importKind(value.keys.cast<String>().toList()) != widget.kind) {
            throw const FormatException('不可更改导入类型');
          }
          if (replacement) value.putIfAbsent(name, () => '');
          if (value[name] is! String || !replacement && value[name].trim().isEmpty ||
              value[group] != null && value[group] is! String) {
            throw const FormatException('请检查来源名称和分组');
          }
          if (!mounted) return;
          setState(() {
            edits[row] = value;
            scripted = _hasScript();
          });
        },
      )),
    ));
  }

  Widget _row(Map row) {
    final checked = selected.contains(row);
    final item = edits[row] ?? row;
    final label = item[name] ?? '';
    final suffix = replacement && (item[group] ?? '').toString().trim().isNotEmpty ? '(${item[group]})' : '';
    // The adapter displays edits, but batch selection uses the initial version comparison.
    final state = old(row) == null ? '新增' : newer(item) ? '更新' : '已有';
    final style = TextStyle(color: _secondary, fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.w400);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 3, 18, 3),
      child: Row(children: [
        Expanded(child: MergeSemantics(child: InkWell(
          onTap: () => toggle([row]),
          child: Row(children: [
            SizedBox(width: 32, child: Checkbox(value: checked, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                activeColor: Theme.of(context).textButtonTheme.style?.foregroundColor?.resolve({}),
                onChanged: (_) => toggle([row]))),
            Flexible(child: Text('$label$suffix', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: style.copyWith(color: Theme.of(context).colorScheme.onSurface))),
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

  PopupMenuItem<String> _menuItem(String key, String label) {
    final checked = keep[key];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopupMenuItem(
      value: key, padding: const EdgeInsets.only(left: 16, right: 20),
      textStyle: TextStyle(fontSize: 16, letterSpacing: 0,
        color: dark ? const Color(0xffb7b7b7) : const Color(0xff383838)),
      child: Semantics(checked: checked, child: Row(children: [
        Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 2),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis))),
        if (checked != null) Icon(checked ? Icons.check_box : Icons.check_box_outline_blank,
          size: 24, color: dark ? Colors.white70 : Colors.black54),
      ])),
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
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 14;
    final notice = count > 0
        ? context.label('import_overwrite', '请确认来源可信。将覆盖 %d 项。').replaceFirst('%d', '$count')
        : context.label('import_trust', '请确认来源可信。');
    final subtitle = warning && !source && !replacement && !largeText && MediaQuery.sizeOf(context).width >= 320;
    final compact = widget.rows.length >= 100 && !largeText;
    final total = widget.rows.length;
    final all = selected.length == total;
    final side = compact ? 10.0 : 12.0;
    const actionWidth = 48.0;
    final button = TextButton.styleFrom(
      padding: EdgeInsets.fromLTRB(side, 11, side, 9),
      minimumSize: const Size(actionWidth, 44), textStyle: const TextStyle(fontSize: 14, letterSpacing: 0),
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
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(title, maxLines: 1,
              style: const TextStyle(fontSize: 20, letterSpacing: 0, fontWeight: FontWeight.w600))),
            if (subtitle) Text(notice, softWrap: true, maxLines: 2, style: const TextStyle(
              fontSize: 12, height: 1.1, letterSpacing: 0, fontWeight: FontWeight.normal)),
          ])),
        actions: [
          if (source || replacement)
            TextButton(onPressed: _group, child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .32),
              child: Text(target.isEmpty ? context.label('diy_source_group', '自定义源分组') : "${append ? '+' : ''}【$target】",
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.w600,
                  color: Theme.of(context).appBarTheme.foregroundColor)),
            )),
          // The final toolbar action has a 12 dp end inset when there is no overflow button.
          if (replacement) const SizedBox(width: 4),
          if (source) SizedBox(width: 44, child: readerMenuButton<String>(
            icon: Icon(Icons.more_vert, color: Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7)),
            tooltip: context.label('more_options', '更多'),
            alignToButton: true,
            onSelected: (key) {
              if (keep.containsKey(key)) {
                final value = !keep[key]!;
                setState(() => keep[key] = value);
                widget.onOptionChanged?.call(key, value);
              } else {
                toggle(widget.rows.where((row) => key == 'new' ? old(row) == null : newer(row)));
              }
            },
            itemBuilder: (_) => [
              if (!rss) ...[
                _menuItem('new', context.label('select_new_source', '选中新增源')),
                _menuItem('update', context.label('select_update_source', '选中更新源')),
              ],
              for (final entry in importOptions.entries)
                _menuItem(entry.key, context.label(entry.value.$1, entry.value.$2)),
            ],
          )),
        ]),
      body: Column(children: [
        if (warning && !subtitle) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text(
          notice, style: Theme.of(context).textTheme.bodySmall,
        )),
        Expanded(child: ListView.builder(
          itemCount: widget.rows.length,
          itemBuilder: (_, i) => _row(widget.rows[i]),
        )),
      ]),
    );
    // Match dialog_recycler_view's wrapping footer. Let it take its natural
    // height and constrain only the scrolling list on small screens.
    final footer = Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(builder: (context, bounds) => Wrap(
        alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(constraints: BoxConstraints(maxWidth: compact && bounds.maxWidth > 3 * actionWidth
              ? bounds.maxWidth - 2 * actionWidth : bounds.maxWidth), child: TextButton(
            style: button, onPressed: () => toggle(widget.rows),
            // Reserve the longer label so toggling the last item cannot move the list.
            child: IndexedStack(index: all ? 1 : 0, alignment: AlignmentDirectional.centerStart, children: [
              Text(selectionCount(context, all ? 0 : selected.length, total)),
              Text(selectionCount(context, total, total)),
            ]))),
          Wrap(children: [
            TextButton(style: button, onPressed: () => Navigator.pop(context),
              child: Text(context.label('cancel', '取消'), style: TextStyle(color: _secondary))),
            TextButton(style: button, onPressed: selected.isEmpty || _saving ? null : _submit,
              child: Text(context.label('ok', '确认'))),
          ]),
        ],
      )));
    final content = PopScope(canPop: !_saving, child: Stack(children: [
      SafeArea(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: SizedBox(height: 56 + 54.0 * widget.rows.length +
              (warning && !subtitle ? 28 : 0) + (largeText ? 64 : 0), child: panel)),
          footer,
        ],
      )),
      if (_groupOpen && widget.options['themeMode'] != '3')
        const Positioned.fill(child: ModalBarrier(dismissible: false, color: Color(0x99000000))),
      if (_saving) ...[
        const Positioned.fill(child: ModalBarrier(dismissible: false, color: Colors.black38)),
        const Positioned.fill(child: Center(child: CircularProgressIndicator(semanticsLabel: '正在保存来源'))),
      ],
    ]));
    return Dialog(
      backgroundColor: Theme.of(context).popupMenuTheme.color,
      elevation: 16,
      shadowColor: Colors.black87,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: content,
    );
  }
}
