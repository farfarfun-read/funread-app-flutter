import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'keyboard_assists.dart';
import 'rule_edit.dart' show prettyRule;
import 'reader_theme.dart';

const _channel = MethodChannel('funread/replaceEdit');

class ReplaceEditPanel extends StatefulWidget {
  const ReplaceEditPanel({super.key});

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
  Future<List<Map>>? _keys;
  Map? _config;
  int _session = 0;
  int _request = 0;
  Map? _base;
  late int _id;
  bool _saving = false;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final key in _fields.keys) {
      _focus[key] = FocusNode();
    }
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'keys':
          setState(() { _keys = keyboardKeys(call.arguments); });
        case 'open':
          await _open(call.arguments);
        case 'insert':
          _insert(call.arguments as String);
      }
    });
    _load();
  }

  Future<void> _submit(bool save) async {
    if (!_ready || _saving) return;
    final text = _fields['timeout']!.text;
    final timeout = text.isEmpty ? 3000 : int.tryParse(text, radix: 10);
    if (timeout == null) {
      await _channel.invokeMethod<void>('timeout');
      return;
    }
    final draft = {
      'id': _id, 'name': _fields['name']!.text, 'group': _fields['group']!.text,
      'pattern': _fields['pattern']!.text, 'replacement': _fields['replacement']!.text,
      'scope': _fields['scope']!.text, 'scopeTitle': _flags['title'], 'scopeContent': _flags['content'],
      'excludeScope': _fields['exclude']!.text, 'isEnabled': _base?['isEnabled'] ?? true,
      'isRegex': _flags['regex'], 'timeoutMillisecond': timeout, 'order': _base?['order'] ?? -2147483648,
    };
    if (!save) {
      await _channel.invokeMethod<void>('copy', prettyRule(draft));
      return;
    }
    final request = ++_request;
    _saving = true;
    try {
      final success = await _channel.invokeMethod<bool>('save', {
        'session': _session, if (_base != null) 'base': jsonEncode(_base), 'draft': jsonEncode(draft),
      });
      if (request == _request && success != true) _saving = false;
    } on PlatformException catch (e) {
      if (mounted && request == _request) _failure(e);
    }
  }

  void _failure(PlatformException error) {
    setState(() {
      _error = error.message ?? error.code;
      _saving = false;
    });
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      _config = config;
      final target = await _channel.invokeMapMethod('ready');
      if (mounted) await _open(target!);
    } on PlatformException catch (e) {
      if (mounted) _failure(e);
    }
  }

  Future<void> _open(Map target) async {
    final session = target['session'] as int;
    if (session < _session) return;
    _session = session;
    final request = ++_request;
    setState(() {
      _ready = false;
      _saving = false;
      _error = null;
    });
    final id = target['id'] as int?;
    try {
      Map? row;
      if (id != null) {
        final store = await _channel.invokeMethod<int>('store');
        if (!mounted || request != _request) return;
        row = await compute(storedReplacement, (store!, id));
        if (!mounted || request != _request) return;
        if (row == null) throw const FormatException('规则已删除，请重新打开');
      }
      _base = row;
      _id = id ?? DateTime.now().millisecondsSinceEpoch;
      _fill(row ?? {...target, 'name': target['pattern']});
    } on FormatException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    } on PlatformException catch (e) {
      if (mounted && request == _request) _failure(e);
    }
  }

  Future<void> _paste() async {
    if (!_ready || _saving) return;
    final request = ++_request;
    try {
      final text = await _channel.invokeMethod<String>('paste');
      if (!mounted || text == null || request != _request) return;
      final row = await compute(clipboardReplacement, text);
      if (!mounted || request != _request) return;
      if (row == null) {
        await _channel.invokeMethod<void>('invalid');
      } else {
        _fill(row);
      }
    } on PlatformException catch (e) {
      if (mounted && request == _request) _failure(e);
    }
  }

  void _fill(Map row) {
    setState(() {
      _ready = true;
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
    _channel.setMethodCallHandler(null);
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
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null || !_ready) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final text = Color(config['text']);
    final labels = config['labels'] as Map;
    Widget field(String key) {
      final numeric = key == 'timeout';
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: TextField(
        controller: _fields[key], focusNode: _focus[key],
        maxLines: numeric ? 1 : null,
        keyboardType: numeric ? TextInputType.number : TextInputType.multiline,
        inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
        style: TextStyle(color: text, fontSize: 18), cursorColor: accent,
        textAlignVertical: TextAlignVertical.bottom,
        decoration: ruleInput(labels[key], accent),
      ));
    }
    Widget check(String key) {
      void toggle() => setState(() => _flags[key] = !_flags[key]!);
      return MergeSemantics(child: InkWell(onTap: toggle, child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 32, height: 32, child: Checkbox(
          activeColor: accent, value: _flags[key], onChanged: (_) => toggle(),
        )),
        Flexible(child: Text(labels[key], style: TextStyle(color: text))),
      ])));
    }
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(children: [
        SizedBox(height: kToolbarHeight + MediaQuery.paddingOf(context).top, child: AppBar(
          leading: BackButton(onPressed: () => _channel.invokeMethod('back')),
          titleSpacing: 4,
          title: Text(labels['editor'], maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: labels['save'], icon: ImageIcon(MemoryImage(config['saveIcon'])),
              onPressed: () => _submit(true)),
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
        )),
        Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(10), child: Column(children: [
        field('name'), field('group'), field('pattern'),
        Row(children: [
          Expanded(child: check('regex')),
          SizedBox.square(dimension: 24, child: IconButton(
            padding: EdgeInsets.zero, tooltip: labels['help'], color: text,
            icon: ImageIcon(MemoryImage(config['help'])), onPressed: () => _channel.invokeMethod<void>('help'),
          )),
        ]),
        field('replacement'),
        Align(alignment: AlignmentDirectional.centerStart, child: Wrap(
          spacing: 10, children: [check('title'), check('content')],
        )),
        field('scope'), field('exclude'), field('timeout'),
      ]))),
      KeyboardBar(channel: _channel, rows: _keys, insert: _insert),
      ]),
    ));
  }
}
