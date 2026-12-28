import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'keyboard_assists.dart';
import 'rule_edit.dart';
import 'source_fields.dart';
import 'source_groups.dart';
import 'replace_edit.dart';

Future<bool> editReplacement(BuildContext context, Library db, Map? row, Map colors) async {
  var changed = false;
  final editor = MaterialPageRoute<void>(
    builder: (route) => ReplaceEditPanel(
      base: row,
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

class LibraryRules extends StatefulWidget {
  const LibraryRules({super.key, required this.library, required this.colors, this.initialTab = 0});
  final int initialTab;
  final Library library;
  final Map colors;

  @override
  State<LibraryRules> createState() => _LibraryRulesState();
}

class _LibraryRulesState extends State<LibraryRules> {
  static const _tabs = ['替换规则', 'TXT 目录', '词典', '辅助按键', '在线朗读'];
  static const _tables = ['replace_rules', 'txtTocRules', 'dictRules', 'keyboardAssists'];
  Library get db => widget.library;
  late int _tab = widget.initialTab;
  late Future<List<Map>> _rows = _load();

  Future<List<Map>> _load() async => _tab == 4
      ? db.speechEngines()
      : _tab == 0
      ? (await db.replacements()).cast<Map>()
      : db.rules(_tables[_tab]);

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
    if (tab == 4) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => SourceFieldsPanel(
            original: row ?? const {},
            rss: false,
            speech: true,
            save: (draft) async {
              if (draft['name'].trim().isEmpty || !draft['url'].startsWith('https://')) {
                throw const FormatException('请填写名称和 HTTPS 语音地址');
              }
              if (draft['header'].trim().isNotEmpty && jsonDecode(draft['header']) is! Map) {
                throw const FormatException('请求头必须为 JSON 对象');
              }
              await db.saveSpeech(row, {
                ...draft,
                'contentType': draft['contentType'].isEmpty ? 'audio/mpeg' : draft['contentType'],
                'header': draft['header'].isEmpty ? null : draft['header'],
              });
            },
          ),
        ),
      );
      return;
    }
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
        case 'groups':
          await Navigator.push<void>(context, MaterialPageRoute(
            builder: (_) => SourceGroupsPanel(db: db, table: 'replace_rules'),
          ));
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
          await Clipboard.setData(
            ClipboardData(text: const JsonEncoder.withIndent('  ').convert(row ?? await _rows)),
          );
          _message('已复制');
        case 'top' || 'bottom':
          await db.moveReplacement(row!, method == 'top');
        case 'delete' || 'switch':
          if (method == 'delete' &&
              await showDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      content: Text('确认删除「${row?['name'] ?? row?['key']}」？'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
                        TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('删除')),
                      ],
                    ),
                  ) !=
                  true) {
            return;
          }
          final bool? enabled = method == 'delete' ? null : row![tab == 0 ? 'isEnabled' : 'enabled'] != true;
          if (tab == 0) {
            await db.changeReplacements([row!], enabled);
          } else if (tab == 4) {
            await db.deleteSpeech(row!);
          } else if (tab == 3) {
            await db.editKey({'action': 'delete', 'index': index});
          } else {
            await db.changeRule(tab == 1, row!, enabled);
          }
      }
      if (mounted && tab == _tab) {
        setState(() {
          _rows = _load();
        });
      }
    } catch (error) {
      _message(error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('规则管理'),
      actions: [
        if (_tab == 0) IconButton(tooltip: '分组管理', icon: const Icon(Icons.folder_outlined),
            onPressed: () => _act('groups')),
        if (_tab == 3) IconButton(tooltip: '按键排序', icon: const Icon(Icons.reorder), onPressed: _orderKeys),
        IconButton(icon: const Icon(Icons.copy_all_outlined), tooltip: '复制全部', onPressed: () => _act('copy')),
        IconButton(icon: const Icon(Icons.add), tooltip: '新建', onPressed: () => _act('edit')),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          SingleChildScrollView(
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
                      trailing: PopupMenuButton<String>(
                        onSelected: (method) => _act(method, row, i),
                        itemBuilder: (_) => [
                          for (final entry in {
                            if (_tab == 0) ...{'test': '测试', 'top': '置顶', 'bottom': '置底'},
                            'copy': '复制',
                            'delete': '删除',
                          }.entries)
                            PopupMenuItem(value: entry.key, child: Text(entry.value)),
                        ],
                      ),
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
