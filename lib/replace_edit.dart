import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'keyboard_assists.dart';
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
  int? _session;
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
        case 'fill':
          _fill(call.arguments);
        case 'insert':
          _insert(call.arguments as String);
      }
    });
    _load();
  }

  Future<void> _submit(bool save) => _channel.invokeMethod<void>('submit', {
    'save': save, 'session': _session,
    for (final field in _fields.entries) field.key: field.value.text,
    ..._flags,
  });

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final data = await _channel.invokeMapMethod('ready');
      if (!mounted) return;
      _config = config;
      _error = null;
      _fill(data);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _fill(Map? row) {
    setState(() {
      if (row == null) return;
      final session = row['session'] as int?;
      if (session != null && session < (_session ?? 0)) return;
      _session = session;
      for (final entry in _fields.entries) {
        entry.value.text = row[entry.key] ?? '';
      }
      _flags.updateAll((key, old) => row[key] ?? old);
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
    if (config == null) return const SizedBox.shrink();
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
                  _channel.invokeMethod<void>('paste');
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
