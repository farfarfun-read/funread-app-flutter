import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  Map? _config;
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
        case 'fill':
          _fill(call.arguments);
        case 'insert':
          _insert(call.arguments as String);
        case 'draft':
          await _channel.invokeMethod<void>('submit', {
            'save': call.arguments,
            for (final field in _fields.entries) field.key: field.value.text,
            ..._flags,
          });
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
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
      return TextField(
        controller: _fields[key], focusNode: _focus[key],
        maxLines: numeric ? 1 : null,
        keyboardType: numeric ? TextInputType.number : TextInputType.multiline,
        inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
        style: TextStyle(color: text, fontSize: 16), cursorColor: accent,
        decoration: InputDecoration(
          labelText: labels[key], floatingLabelStyle: TextStyle(color: accent),
          contentPadding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          focusedBorder: UnderlineInputBorder(borderSide: BorderSide(width: 2, color: accent)),
        ),
      );
    }
    Widget check(String key) {
      void toggle() => setState(() => _flags[key] = !_flags[key]!);
      return MergeSemantics(child: InkWell(onTap: toggle, child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 32, height: 36, child: Checkbox(
          activeColor: accent, value: _flags[key], onChanged: (_) => toggle(),
        )),
        Flexible(child: Text(labels[key], style: TextStyle(color: text))),
      ])));
    }
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: SingleChildScrollView(padding: const EdgeInsets.all(10), child: Column(children: [
        field('name'), field('group'), field('pattern'),
        Row(children: [
          Expanded(child: check('regex')),
          SizedBox.square(dimension: 24, child: IconButton(
            padding: EdgeInsets.zero, tooltip: labels['help'], color: text,
            icon: ImageIcon(MemoryImage(config['help'])), onPressed: () => _channel.invokeMethod<void>('help'),
          )),
        ]),
        field('replacement'),
        Row(children: [
          Flexible(child: check('title')), const SizedBox(width: 10), Flexible(child: check('content')),
        ]),
        field('scope'), field('exclude'), field('timeout'),
      ])),
    ));
  }
}
