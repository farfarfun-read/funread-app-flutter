import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'keyboard_assists.dart';
import 'rule_edit.dart' show prettyRule;
import 'reader_theme.dart';

class ReplaceEditPanel extends StatefulWidget {
  const ReplaceEditPanel({
    super.key,
    required this.config,
    required this.keys,
    required this.onSave,
    required this.help,
    this.base,
    this.pattern = '',
    this.scope = '',
    this.regex = true,
  });
  final Map config;
  final Future<List<Map>> keys;
  final Map? base;
  final String pattern, scope;
  final bool regex;
  final Future<void> Function(Map?, Map) onSave;
  final ValueChanged<bool> help;

  @override
  State<ReplaceEditPanel> createState() => _ReplaceEditState();
}

class _ReplaceEditState extends State<ReplaceEditPanel> {
  final _fields = {
    for (final key in ['name', 'group', 'pattern', 'replacement', 'scope', 'exclude', 'timeout'])
      key: TextEditingController(),
  };
  final _focus = <String, FocusNode>{};
  final _flags = {'regex': false, 'title': false, 'content': true};
  late final int _id;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final key in _fields.keys) {
      _focus[key] = FocusNode();
    }
    _id = widget.base?['id'] ?? DateTime.now().millisecondsSinceEpoch;
    _fill(widget.base ?? {
      'pattern': widget.pattern, 'name': widget.pattern, 'isRegex': widget.regex, 'scope': widget.scope,
    });
  }

  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit(bool save) async {
    if (_saving) return;
    final text = _fields['timeout']!.text;
    final timeout = text.isEmpty ? 3000 : int.tryParse(text, radix: 10);
    if (timeout == null) {
      _message('请输入有效的超时时间');
      return;
    }
    final draft = {
      'id': _id,
      'name': _fields['name']!.text,
      'group': _fields['group']!.text,
      'pattern': _fields['pattern']!.text,
      'replacement': _fields['replacement']!.text,
      'scope': _fields['scope']!.text,
      'scopeTitle': _flags['title'],
      'scopeContent': _flags['content'],
      'excludeScope': _fields['exclude']!.text,
      'isEnabled': widget.base?['isEnabled'] ?? true,
      'isRegex': _flags['regex'],
      'timeoutMillisecond': timeout,
      'order': widget.base?['order'] ?? -2147483648,
    };
    if (!save) {
      await Clipboard.setData(ClipboardData(text: prettyRule(draft)));
      _message('已复制');
      return;
    }
    _saving = true;
    try {
      await widget.onSave(widget.base, draft);
      if (mounted) Navigator.maybePop(context);
    } catch (error) {
      _message('$error');
    } finally {
      _saving = false;
    }
  }

  Future<void> _paste() async {
    if (_saving) return;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted || text == null) return;
      final row = await compute(clipboardReplacement, text);
      if (!mounted || _saving) return;
      if (row == null) {
        _message('剪贴板内容无效');
      } else {
        _fill(row);
      }
    } catch (error) {
      _message('$error');
    }
  }

  void _fill(Map row) {
    setState(() {
      for (final entry in _fields.entries) {
        entry.value.text = switch (entry.key) {
          'timeout' => (row['timeoutMillisecond'] ?? 3000).toString(),
          'exclude' => row['excludeScope'] ?? '',
          _ => row[entry.key] ?? '',
        };
      }
      _flags['title'] = row['scopeTitle'] ?? false;
      _flags['content'] = row['scopeContent'] ?? true;
      _flags['regex'] = row['isRegex'] ?? true;
    });
  }

  void _insert(String text) {
    for (final key in _fields.keys) {
      if (!_focus[key]!.hasFocus) continue;
      if (key == 'timeout') text = text.replaceAll(RegExp('[^0-9]'), '');
      if (text.isEmpty) return;
      final field = _fields[key]!;
      final selection = field.selection;
      final start = selection.isValid ? selection.start : field.text.length;
      final end = selection.isValid ? selection.end : start;
      field.value = TextEditingValue(
        text: field.text.replaceRange(start, end, text),
        selection: TextSelection.collapsed(offset: start + text.length),
      );
      return;
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final accent = Color(config['accent']);
    final text = Color(config['text']);
    final labels = config['labels'] as Map;
    Widget field(String key) {
      final numeric = key == 'timeout';
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TextField(
          controller: _fields[key],
          focusNode: _focus[key],
          maxLines: numeric ? 1 : null,
          keyboardType: numeric ? TextInputType.number : TextInputType.multiline,
          inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
          style: TextStyle(color: text, fontSize: 18),
          cursorColor: accent,
          textAlignVertical: TextAlignVertical.bottom,
          decoration: ruleInput(labels[key], accent),
        ),
      );
    }

    Widget check(String key) {
      void toggle() => setState(() => _flags[key] = !_flags[key]!);
      return MergeSemantics(
        child: InkWell(
          onTap: toggle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: Checkbox(activeColor: accent, value: _flags[key], onChanged: (_) => toggle()),
              ),
              Flexible(
                child: Text(labels[key], style: TextStyle(color: text)),
              ),
            ],
          ),
        ),
      );
    }

    return ReaderTheme(
      config: config,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Color(config['background']),
        body: Column(
          children: [
            SizedBox(
              height: kToolbarHeight + MediaQuery.paddingOf(context).top,
              child: AppBar(
                leading: const BackButton(),
                titleSpacing: 4,
                title: Text(labels['editor'], maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: labels['save'],
                    icon: const Icon(Icons.save_outlined),
                    onPressed: () => _submit(true),
                  ),
                  PopupMenuButton<String>(
                    tooltip: labels['more'],
                    onSelected: (action) {
                      if (action == 'paste') {
                        _paste();
                      } else {
                        _submit(false);
                      }
                    },
                    itemBuilder: (_) => [
                      for (final key in ['copy', 'paste']) PopupMenuItem(value: key, child: Text(labels[key])),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: Column(
                  children: [
                    field('name'),
                    field('group'),
                    field('pattern'),
                    Row(
                      children: [
                        Expanded(child: check('regex')),
                        SizedBox.square(
                          dimension: 24,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            tooltip: labels['help'],
                            color: text,
                            icon: const Icon(Icons.help_outline),
                            onPressed: () => widget.help(false),
                          ),
                        ),
                      ],
                    ),
                    field('replacement'),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(spacing: 10, children: [check('title'), check('content')]),
                    ),
                    field('scope'),
                    field('exclude'),
                    field('timeout'),
                  ],
                ),
              ),
            ),
            KeyboardBar(help: () => widget.help(true), rows: widget.keys, insert: _insert),
          ],
        ),
      ),
    );
  }
}
