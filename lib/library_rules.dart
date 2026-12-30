import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'app_labels.dart';
import 'document.dart' show readerTextDialog;
import 'library_sources.dart' show openWeb;
import 'reader_theme.dart';
import 'share_json.dart';
import 'selection_bar.dart';
import 'slide_selection.dart';
import 'keyboard_assists.dart';
import 'rule_edit.dart';
import 'source_fields.dart';
import 'source_login.dart' show showSpeechLogin, manageSpeechLogin;
import 'source_session.dart' show clearSpeechLogin;
import 'source_groups.dart';
import 'replace_edit.dart';

Future<bool> editReplacement(BuildContext context, Library db, Map? row, Map colors, {String? pattern, String scope = ''}) async {
  var changed = false;
  final editor = MaterialPageRoute<void>(
    builder: (route) => ReplaceEditPanel(
      base: row,
      pattern: pattern ?? '',
      regex: pattern == null,
      scope: scope,
      keys: db.rules('keyboardAssists').then((rows) => rows.where((r) => r['type'] == 0).toList()),
      config: {
        ...colors,
        'labels': const {
          'name': '名称',
          'group': '分组',
          'pattern': '查找内容',
          'replacement': '替换为',
          'scope': '适用书名或书源',
          'exclude': '排除书名或书源',
          'timeout': '超时（毫秒）',
          'regex': '使用正则表达式',
          'title': '标题',
          'content': '正文',
          'editor': '编辑替换规则',
          'save': '保存',
          'more': '更多',
          'copy': '复制',
          'paste': '粘贴',
          'help': '帮助',
        },
      },
      help: (keyboard) => showDialog<void>(
        context: route,
        builder: (dialog) => AlertDialog(
          title: Text(keyboard ? '辅助按键' : '替换规则'),
          content: Text(
            keyboard ? '在规则管理的「辅助按键」页编辑常用符号。点击符号可替换当前选区。' : r'留空作用范围可应用到所有书籍。正则表达式用括号捕获文本，替换时用 $1 引用第一个分组。',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('知道了'))],
        ),
      ),
      onSave: (base, draft) async {
        await db.saveReplacement(base, draft);
        changed = true;
      },
    ),
  );
  await Navigator.push(context, editor);
  await editor.completed;
  return changed;
}

Future<void> editSpeechEngine(BuildContext context, Library db, Map? row, Map colors,
    {ValueChanged<Map>? onSaved}) async {
  var current = row;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (route) => SourceFieldsPanel(
        original: row ?? const {},
        rss: false,
        speech: true,
        colors: colors,
        login: (engine) => showSpeechLogin(route, engine),
        speechAction: (action) => manageSpeechLogin(route, current, action),
        help: (_) async {
          final text = await rootBundle.loadString('android/app/src/main/assets/web/help/md/httpTTSHelp.md');
          if (!route.mounted) return;
          final title = route.label('help', '帮助');
          await readerTextDialog(route, colors, title, text, close: route.label('close', '关闭'),
              link: (dialog, url) => openWeb(dialog, db, title, url));
        },
        persist: (draft, changed) async {
          if (!changed && current != null) {
            final rows = await db.speechEngines();
            final old = current!;
            if (!rows.any((r) => r['id'] == old['id'] && r['lastUpdateTime'] == old['lastUpdateTime'])) {
              throw const FormatException('语音服务已变更，请重新打开');
            }
            return old;
          }
          if (draft['name'].trim().isEmpty || !draft['url'].startsWith('https://')) {
            throw const FormatException('请填写名称和 HTTPS 语音地址');
          }
          for (final field in ['header', 'loginUi']) {
            if (draft[field].trim().isEmpty) continue;
            try {
              final value = jsonDecode(draft[field]);
              if (field == 'header' ? value is! Map : value is! List) throw const FormatException();
            } on FormatException {
              throw FormatException(field == 'header' ? '请求头必须为 JSON 对象' : '登录 UI 必须为 JSON 数组');
            }
          }
          final saved = await db.saveSpeech(current, {
            ...draft,
            'contentType': draft['contentType'].isEmpty ? 'audio/mpeg' : draft['contentType'],
            for (final field in ['header', 'loginUi', 'loginUrl', 'loginCheckJs', 'jsLib'])
              if (draft[field].isEmpty) field: null,
          });
          final previous = current;
          current = saved;
          onSaved?.call(saved);
          if (previous != null && (previous['loginUrl'] as String?)?.trim().isNotEmpty == true) {
            await clearSpeechLogin(previous);
          }
          return saved;
        },
      ),
    ),
  );
}

// The reader also lists system packages and temporary voices. Only export
// the database-backed engines, in the order displayed by HttpTTS.all.
Widget speechEngineMenu(Library db, Map colors, FutureOr<List<Map>> engines, {
  Future<void> Function(String)? importRules,
}) => Builder(
  builder: (context) => readerMenuButton<String>(
    tooltip: context.label('more_options', '更多选项'),
    alignToButton: true,
    itemBuilder: (_) => [
      for (final option in {
        if (importRules != null) ...{
          'defaults': context.label('import_default_rule', '导入默认规则'),
          'file': context.label('import_local', '本地导入'),
          'url': context.label('import_on_line', '网络导入'),
        },
        'export': context.label('export', '导出'),
      }.entries)
        readerMenuOption(Color(colors['text']), option.key, option.value),
    ],
    onSelected: (action) async {
      try {
        if (action != 'export') return await importRules!(action);
        final rows = await db.publishedSources('httpTts', await engines);
        if (!context.mounted) return;
        final text = const JsonEncoder.withIndent('  ').convert(rows.map(speechEngineRecord).toList());
        await exportJson(context, colors, speechEngineFile, utf8.encode(text));
      } catch (error) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    },
  ),
);

class LibraryRules extends StatefulWidget {
  const LibraryRules({super.key, required this.library, required this.colors, required this.importRules, required this.help, this.initialTab, this.selectedRule});
  final int? initialTab;
  final String? selectedRule;
  final Future<void> Function(String, int) importRules;
  final Future<void> Function(int) help;
  final Library library;
  final Map colors;

  @override
  State<LibraryRules> createState() => _LibraryRulesState();
}

class _LibraryRulesState extends State<LibraryRules> {
  static const _tabs = ['替换规则', 'TXT 目录', '词典', '辅助按键', '在线朗读'];
  static const _tables = ['replace_rules', 'txtTocRules', 'dictRules', 'keyboardAssists'];
  Library get db => widget.library;
  late int _tab = widget.initialTab ?? 0;
  final _filter = TextEditingController();
  // Replacement IDs are integers, TXT IDs and dictionary names are strings.
  final _selected = <Object>{};
  bool _isSelected(Map row) => _selected.contains(row['id']);
  int _generation = 0;
  String? get _pattern => widget.selectedRule;
  String? _chosenId;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }
  late Future<List<Map>> _rows = _load();

  List<String> _groups = [];
  List<Map>? _dragRows;

  Future<List<Map>> _load() async {
    _generation++;
    if (_tab == 4) return db.speechEngines();
    if (_tab != 0) {
      final rows = await db.rules(_tables[_tab]);
      if (_pattern != null) _chosenId ??= rows.where((row) => row['rule'] == _pattern).firstOrNull?['id'];
      return rows;
    }
    if (widget.initialTab == null) return (await db.replacements()).cast<Map>();
    final query = _filter.text;
    final table = query == context.label('no_group', '未分组') ? 'ungrouped' : 'replace_rules';
    final result = await db.sources(table, query);
    if (mounted && _filter.text == query) _groups = List<String>.from(result['groups']);
    return (result['items'] as List).cast<Map>();
  }

  void _search() => setState(() {
    _dragRows = null;
    _rows = _load();
  });

  Future<void> _reorder(int from, int to) async {
    final items = _dragRows;
    _dragRows = null;
    if (items == null || from == to) return;
    final request = _rows;
    try {
      if (_tab == 0) {
        await db.reorderReplacements(items, from, to);
      } else {
        await db.reorderRules(_tab == 1, items, from, to, picker: _pattern != null);
      }
    } catch (error) {
      _message(error);
    }
    if (!mounted || _rows != request) return;
    setState(() {
      _rows = _load();
    });
  }

  void _message(Object text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$text')));
  }

  Future<Map?> _form(String title, Map? base, Map<String, String> fields) {
    final draft = <String, String>{for (final key in fields.keys) key: base?[key] ?? ''};
    return showDialog<Map>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in fields.entries)
              TextFormField(
                initialValue: draft[entry.key],
                maxLines: null,
                decoration: InputDecoration(labelText: entry.value),
                onChanged: (v) => draft[entry.key] = v,
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, draft), child: const Text('确定')),
        ],
      ),
    );
  }

  Future<void> _edit(Map? row, int? index) async {
    if (_tab == 0) {
      await editReplacement(context, db, row, widget.colors);
      return;
    }
    final tab = _tab;
    if (tab == 4) return editSpeechEngine(context, db, row, widget.colors);
    if (tab == 3) {
      final draft = await _form(_tabs[tab], row, {'key': '按键文字', 'value': '插入内容'});
      if (draft == null) return;
      if (draft['key'].trim().isEmpty) throw const FormatException('请填写按键文字');
      await db.editKey({'action': 'save', 'index': ?index, ...draft});
      return;
    }
    final toc = tab == 1;
    await showDialog<void>(
      context: context,
      builder: (dialog) => RuleEditPanel(
        config: {
          ...widget.colors,
          'card': widget.colors['background'],
          'labels': {
            'title': _tabs[tab],
            'name': '名称',
            'save': '保存',
            'cancel': '取消',
            'more': '更多',
            'copy': '复制',
            'paste': '粘贴',
            if (toc) ...{
              'regex': '章节标题正则表达式',
              'example': '示例',
            } else ...{
              'url': '查询地址，使用 {{key}} 作为查词占位符',
              'show': '显示规则',
            },
          },
        },
        base: row,
        copy: (text) => Clipboard.setData(ClipboardData(text: text)),
        paste: () async => (await Clipboard.getData(Clipboard.kTextPlain))?.text,
        cancel: () => Navigator.pop(dialog),
        save: (draft) async {
          if (draft['name'].trim().isEmpty) throw const FormatException('请填写名称');
          await db.saveRule(toc, row, draft);
          if (dialog.mounted) Navigator.pop(dialog);
          return true;
        },
      ),
    );
  }

  Future<void> _orderKeys() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => KeyboardAssists(
          config: {
            ...widget.colors,
            'labels': const {
              'add': '添加',
              'title': '辅助按键',
              'edit': '编辑',
              'ok': '确定',
              'cancel': '取消',
              'delete': '删除',
              'retry': '重试',
            },
          },
          load: () => db.rules('keyboardAssists'),
          change: db.editKey,
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _rows = _load();
      });
    }
  }

  Future<void> _act(String method, [Map? row, int? index]) async {
    final tab = _tab;
    try {
      switch (method) {
        case 'help':
          return await widget.help(tab);
        case 'file' || 'url' || 'scan' || 'defaults':
          await widget.importRules(method, tab);
        case 'groups':
          await showSourceGroups(context, db, 'replace_rules', widget.colors);
        case 'edit':
          await _edit(row, index);
        case 'test':
          final input = await _form('测试替换', null, {'text': '测试文本'});
          if (input == null) return;
          final result = await db.previewRule(row!, input['text']);
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('替换结果'),
              scrollable: true,
              content: SelectableText(result),
              actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('关闭'))],
            ),
          );
        case 'copy':
          final items = row == null ? await _rows : [row];
          final published = tab == 4 ? (await db.publishedSources('httpTts', items)).map(speechEngineRecord).toList() : items;
          await Clipboard.setData(
            ClipboardData(text: const JsonEncoder.withIndent('  ').convert(row == null ? published : published.single)),
          );
          _message('已复制');
        case 'top' || 'bottom':
          if (tab == 1) {
            await db.moveTocRule(row!, method == 'top');
          } else {
            await db.moveReplacements([row!], method == 'top');
          }
        case 'delete' || 'switch':
          if (method == 'delete') {
            final confirmed = await confirmSelectionDelete(context, widget.colors, name: row?['name'] ?? row?['key']);
            if (!confirmed || !mounted || tab != _tab) return;
          }
          final bool? enabled = method == 'delete' ? null : row![tab == 0 ? 'isEnabled' : 'enabled'] != true;
          if (tab == 0) {
            await db.changeReplacements([row!], enabled);
          } else if (tab == 4) {
            await db.deleteSpeech(row!);
            if ((row['loginUrl'] as String?)?.trim().isNotEmpty == true) await clearSpeechLogin(row);
          } else if (tab == 3) {
            await db.editKey({'action': 'delete', 'index': index});
          } else {
            await db.changeRules(tab == 1, [row!], enabled);
          }
      }
      if (mounted && tab == _tab) {
        setState(() {
          if (method == 'delete') _selected.remove(row?['id']);
          _rows = _load();
        });
      }
    } catch (error) {
      _message(error);
    }
  }

  Future<void> _batch(String action, List<Map> rows) async {
    if (rows.isEmpty) return;
    try {
      if (action == 'export' || action == 'share' || action == 'copy') {
        final tab = _tab;
        final bytes = _tab == 0 ? utf8.encode(prettyRule(await db.exportReplacements(rows))) : exportRules(rows, _tab == 1);
        if (action == 'copy') {
          await Clipboard.setData(ClipboardData(text: utf8.decode(bytes)));
          if (mounted) _message('已复制');
        } else {
          final name = ['exportReplaceRule.json', 'exportTxtTocRule.json', 'exportDictRule.json'][tab];
          if (!mounted || tab != _tab) return;
          if (action == 'share') {
            await shareJson(context, name, bytes, '分享所选');
          } else {
            await exportJson(context, widget.colors, name, bytes);
          }
        }
        return;
      }
      final enabled = action == 'delete' ? null : action == 'enable';
      // DictRuleActivity deletes the checked rows directly. Single-row deletion always asks.
      if (enabled == null && _tab != 2 && (!await confirmSelectionDelete(context, widget.colors) || !mounted)) return;
      if (action == 'top' || action == 'bottom') {
        await db.moveReplacements(rows, action == 'top', batch: true);
      } else if (_tab == 0) {
        await db.changeReplacements(rows, enabled);
      } else {
        await db.changeRules(_tab == 1, rows, enabled);
      }
      if (mounted) {
        setState(() {
          if (action == 'delete') _selected.removeAll(rows.map((row) => row['id']));
          _rows = _load();
        });
      }
    } catch (error) {
      if (mounted) _message(error);
    }
  }

  Widget _selection(List<Map> rows) {
    final selected = rows.where(_isSelected).toList();
    final all = rows.isNotEmpty && selected.length == rows.length;
    final menu = {
      'enable': context.label('enable_selection', '启用所选'),
      'disable': context.label('disable_selection', '禁用所选'),
      if (_tab == 0) 'top': context.label('selection_to_top', '置顶所选'),
      if (_tab == 0) 'bottom': context.label('selection_to_bottom', '置底所选'),
      'export': context.label('export_selection', '导出所选'),
    };
    final actions = {
      ...menu,
      'share': '分享所选',
      'copy': all ? '复制全部' : '复制所选',
    };
    return SelectionBar(
      config: {
        ...widget.colors, 'bottom': widget.colors['bottom'] ?? widget.colors['background'], 'bottomText': widget.colors['text'],
        'disabled': Theme.of(context).disabledColor.toARGB32(), 'elevation': 0,
        'labels': {'inverse': context.label('revert_selection', '反选'), 'more': '批量操作'},
      },
      selection: {
        'enabled': selected.isNotEmpty, 'all': all, 'revision': _generation,
        'count': selectionCount(context, selected.length, rows.length),
      },
      mainLabel: context.label('delete', '删除'),
      menu: actions.values.toList().asMap(), moreFrom: menu.length,
      send: (action) {
        if (action == 'main') {
          _batch('delete', selected);
          return;
        }
        setState(() {
          for (final row in rows) {
            if (action == 'all' ? !all : !_isSelected(row)) {
              _selected.add(row['id']);
            } else {
              _selected.remove(row['id']);
            }
          }
        });
      },
      onMenu: (action, revision) {
        if (revision == _generation) _batch(actions.keys.elementAt(action), selected);
      },
    );
  }

  void _toggle(Map row) {
    if (_pattern != null) {
      _chosenId = row['id'];
    } else if (!_selected.add(row['id'])) {
      _selected.remove(row['id']);
    }
  }

  Widget _rule(Map row, int i) {
    final group = _tab == 0 ? (row['group'] as String? ?? '').trim() : '';
    void toggle() => setState(() => _toggle(row));
    return InkWell(
      onTap: toggle,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: _tab == 2 ? 8 : 16, vertical: _tab == 1 ? 16 : 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(constraints: const BoxConstraints(minHeight: 36), child: Row(children: [
            Expanded(child: MergeSemantics(child: InkWell(
              onTap: toggle,
              child: Row(children: [
                SizedBox(width: 32, height: 36, child: _pattern == null
                    ? Checkbox(value: _isSelected(row), onChanged: (_) => toggle())
                    : Radio<Map>(value: row, activeColor: Color(widget.colors['accent']))),
                Expanded(child: Text(group.isEmpty ? row['name'] : "${row['name']} ($group)", maxLines: _tab == 2 ? null : 1,
                    overflow: _tab != 2 && _pattern == null ? TextOverflow.ellipsis : TextOverflow.clip,
                    style: const TextStyle(fontSize: 14, letterSpacing: 0))),
              ]),
            ))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child:
              SizedBox(width: 48, height: 36, child: Switch(value: row[_tab == 0 ? 'isEnabled' : 'enabled'] == true,
                onChanged: (_) => _act('switch', row, i)))),
            SizedBox.square(dimension: 36, child: IconButton(
              tooltip: context.label('edit', '编辑'), padding: const EdgeInsets.all(6),
              icon: const ImageIcon(AssetImage('assets/navigation/edit.png')),
              onPressed: () => _act('edit', row, i),
            )),
            SizedBox.square(dimension: 36, child: _tab == 2 || _pattern != null ? IconButton(
              tooltip: context.label('delete', '删除'), padding: const EdgeInsets.all(6),
              icon: ImageIcon(AssetImage(_pattern == null
                  ? 'assets/navigation/outline_delete.png' : 'assets/navigation/clear_all.png')),
              onPressed: () => _act('delete', row, i),
            ) : _menu(row, i)),
          ])),
          if (_tab == 1)
            Text(row['example'] ?? '',
                style: TextStyle(fontSize: 12, height: 1.5, color: Color(widget.colors['secondary']))),
        ]),
      ),
    );
  }

  Widget _menu(Map row, int i) {
    final revision = _generation;
    final menu = {
      if (_tab == 0 || _tab == 1) ...{
        'top': context.label('to_top', '置顶'),
        'bottom': context.label('to_bottom', '置底'),
      } else 'copy': '复制',
      'delete': context.label('delete', '删除'),
    };
    return managementMenuButton<String>(
      tooltip: context.label('more_menu', '更多选项'),
      text: Color(widget.colors['text']),
      menu: {
        ...menu,
        if (_tab == 0) 'test': context.label('test', '测试'),
        if (_tab == 0 || (_tab == 1 && widget.initialTab == null)) 'copy': '复制',
      },
      moreFrom: menu.length,
      onSelected: (method) {
        if (revision == _generation) _act(method, row, i);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final separate = widget.initialTab != null;
    final toolbarIcon = Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7);
    final menuText = Color(widget.colors['text']);
    return Scaffold(
    backgroundColor: Color(widget.colors['background']),
    appBar: AppBar(
      leading: _pattern == null && separate && Navigator.canPop(context) ? BackButton(color: toolbarIcon) : null,
      automaticallyImplyLeading: _pattern == null,
      primary: _pattern == null,
      elevation: _pattern == null ? null : 0,
      titleSpacing: separate && _tab == 0 ? 0 : null,
      title: !separate ? const Text('规则管理') : _tab == 0 ? ReaderSearchField(
        config: {...widget.colors, 'labels': {'clear': context.label('clear', '清空')}},
        hint: context.label('replace_purify_search', '替换净化-搜索'),
        controller: _filter, onChanged: (_) => _search(),
      ) : Text(_tab == 1 ? context.label('txt_toc_rule', 'TXT 目录规则') : context.label('dict_rule', '字典规则')),
      actions: [
        if (_tab == 0 && !separate) IconButton(tooltip: '分组管理', icon: const ImageIcon(AssetImage('assets/navigation/groups.png')),
            onPressed: () => _act('groups')),
        if (_tab == 0 && separate) readerMenuButton<String>(
          icon: const ImageIcon(AssetImage('assets/navigation/groups.png')),
          tooltip: context.label('menu_action_group', '分组'),
          onSelected: (key) {
            if (key == 'manage') {
              _act('groups');
              return;
            }
            _filter.text = key;
            _search();
          },
          itemBuilder: (_) => [
            readerMenuOption(menuText, 'manage', context.label('group_manage', '分组管理')),
            readerMenuOption(menuText, context.label('no_group', '未分组'), context.label('no_group', '未分组')),
            for (final name in _groups) readerMenuOption(menuText, 'group:$name', name),
          ],
        ),
        if (_tab == 3) IconButton(tooltip: '按键排序', icon: const Icon(Icons.reorder), onPressed: _orderKeys),
        if (!separate || _tab != 0)
          IconButton(icon: const Icon(Icons.add), tooltip: '新建', onPressed: () => _act('edit')),
        if (!separate && _tab == 4) speechEngineMenu(db, widget.colors, _rows, importRules: _act),
        if (!separate)
          IconButton(icon: const Icon(Icons.copy_all_outlined), tooltip: '复制全部', onPressed: () => _act('copy'))
        else
          SizedBox(width: 40, child: readerMenuButton<String>(
            icon: Transform.translate(offset: const Offset(-2, 0), child: Icon(Icons.more_vert, color: toolbarIcon)),
            tooltip: context.label('more_options', '更多选项'),
            onSelected: _act,
            itemBuilder: (_) => [
              for (final entry in {
                if (_tab == 0) 'edit': context.label('add_replace_rule', '新建替换'),
                'file': context.label('import_local', '本地导入'),
                'url': context.label('import_on_line', '网络导入'),
                'scan': context.label('import_by_qr_code', '二维码导入'),
                if (_tab != 0) 'defaults': context.label('import_default_rule', '导入默认规则'),
                'help': context.label('help', '帮助'),
              }.entries)
                readerMenuOption(menuText, entry.key, entry.value,
                    asset: switch (entry.key) {'edit' => 'add', 'help' => 'help', _ => 'import'}),
            ],
          )),
      ],
    ),
    body: SafeArea(
      bottom: !separate,
      child: Column(
        children: [
          if (!separate) SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, label) in _tabs.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: i == _tab,
                      onSelected: (_) => setState(() {
                        if (_tab != i) _selected.clear();
                        _tab = i;
                        _rows = _load();
                      }),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map>>(
              future: _rows,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snapshot.requireData;
                if (separate) {
                  final list = SlideSelectionList(
                    rows: rows, enabled: _pattern == null, isSelected: _isSelected,
                    onToggle: (changes) => setState(() => changes.forEach(_toggle)),
                    onReorderStart: (_) => _dragRows = rows,
                    onReorderItem: _reorder,
                    itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                      key: ValueKey(rows[i]['id']), index: i,
                      child: Column(children: [_rule(rows[i], i), const ReaderDivider()]),
                    ),
                  );
                  if (_pattern == null) return Column(children: [Expanded(child: list), _selection(rows)]);
                  final chosen = rows.where((item) => item['id'] == _chosenId).firstOrNull;
                  final action = TextButton.styleFrom(
                    minimumSize: const Size(52, 44),
                    padding: const EdgeInsets.all(12),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0),
                  );
                  return Column(children: [
                    Expanded(child: RadioGroup<Map>(
                      groupValue: chosen, onChanged: (row) => setState(() => _chosenId = row?['id']),
                      child: list,
                    )),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton(style: action, onPressed: () => Navigator.pop(context),
                          child: Text(context.label('cancel', '取消'),
                              style: TextStyle(color: Color(widget.colors['secondary'])))),
                      const SizedBox(width: 16),
                      TextButton(style: action, onPressed: chosen != null ? () => Navigator.pop(context, chosen['rule']) : null,
                          child: Text(context.label('ok', '确认'))),
                      const SizedBox(width: 16),
                    ]),
                  ]);
                }
                if (rows.isEmpty) return Center(child: Text('暂无${_tabs[_tab]}，点击右上角添加'));
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    return ListTile(
                      leading: _tab >= 3
                          ? null
                          : Switch(
                              value: row[_tab == 0 ? 'isEnabled' : 'enabled'] == true,
                              onChanged: (_) => _act('switch', row, i),
                            ),
                      title: Text(row['name'] ?? row['key']),
                      subtitle: Text(
                        row[const ['pattern', 'rule', 'urlRule', 'value', 'url'][_tab]],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _act('edit', row, i),
                      trailing: _menu(row, i),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  }
}
