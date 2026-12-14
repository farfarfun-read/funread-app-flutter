import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/sourceFields');

class SourceFieldsPanel extends StatefulWidget {
  const SourceFieldsPanel({super.key});

  @override
  State<SourceFieldsPanel> createState() => _SourceFieldsState();
}

class _SourceFieldsState extends State<SourceFieldsPanel> {
  Map? _config;
  String? _error;
  int _revision = -1;
  List<Map> _rows = [];
  List<_CodeController?> _inputs = [];

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'fields') _display(call.arguments);
      if (call.method == 'insert') {
        for (final (index, input) in _inputs.indexed) {
          if (input == null || !input.focus.hasFocus) continue;
          final selection = input.selection;
          final start = selection.isValid ? selection.start : input.text.length;
          final end = selection.isValid ? selection.end : start;
          final insert = call.arguments as String;
          input.value = TextEditingValue(
            text: input.text.replaceRange(start, end, insert),
            selection: TextSelection.collapsed(offset: start + insert.length),
          );
          _change(index, input.text);
          return;
        }
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      _config = await _channel.invokeMapMethod('config');
      final data = await _channel.invokeMapMethod('ready');
      _error = null;
      if (mounted) _display(data!);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _display(Map data) {
    final revision = data['revision'] as int;
    if (revision < _revision) return;
    final rows = List<Map>.from(data['fields']);
    final syntax = List<List>.from(_config!['syntax']);
    final formats = _config!['fieldSyntax'] as Map?;
    final patterns = <String?, RegExp>{};
    final old = _inputs;
    setState(() {
      _revision = revision;
      _rows = rows;
      _inputs = List.generate(rows.length, (i) {
        final value = rows[i]['value'];
        if (value is bool) return null;
        final mode = formats?[rows[i]['key']] as String?;
        final rules = mode == null ? syntax : syntax.where((rule) => rule[1] == mode);
        final pattern = patterns.putIfAbsent(mode, () => _syntaxPattern(rules));
        final input = _CodeController(value, pattern, [for (final entry in rules) Color(entry.last)], mode);
        input.focus.addListener(() {
          if (revision != _revision) return;
          _channel.invokeMethod<void>('focus', {'revision': revision, 'index': input.focus.hasFocus ? i : -1});
        });
        return input;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final input in old) {
        input?.dispose();
      }
    });
  }

  void _change(int index, Object value) {
    _channel.invokeMethod<void>('change', {
      'revision': _revision, 'index': index, 'value': value.toString(),
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    for (final input in _inputs) {
      input?.dispose();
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
    final card = config['card'] != null;
    final fields = ListView.builder(
        shrinkWrap: card,
        key: ValueKey(_revision), padding: EdgeInsets.zero, itemCount: _rows.length,
        itemBuilder: (_, index) {
          final row = _rows[index];
          final input = _inputs[index];
          if (input == null) {
            void toggle() {
              setState(() => row['value'] = !(row['value'] as bool));
              _change(index, row['value']);
            }
            return Padding(padding: const EdgeInsets.all(3), child: Column(children: [
              MergeSemantics(child: InkWell(onTap: toggle, child: Row(children: [
                SizedBox(width: 32, height: 48, child: Checkbox(
                  value: row['value'], activeColor: accent, onChanged: (_) => toggle(),
                )),
                Expanded(child: Text(row['hint'], style: TextStyle(color: text))),
              ]))),
              ReaderDivider(color: Color(config['secondary'])),
            ]));
          }
          return Padding(padding: EdgeInsets.fromLTRB(4, card ? 0 : 3, 4, 0), child: TextField(
            controller: input, focusNode: input.focus, onChanged: (value) => _change(index, value),
            keyboardType: TextInputType.multiline, autocorrect: false, enableSuggestions: false,
            smartDashesType: SmartDashesType.disabled, smartQuotesType: SmartQuotesType.disabled,
            minLines: 1, maxLines: config['maxLines'] == 2147483647 ? null : config['maxLines'],
            inputFormatters: input.mode == 'plain' ? null : [const SourceIndent()],
            style: TextStyle(fontSize: 18, color: text), cursorColor: accent,
            textAlignVertical: TextAlignVertical.bottom,
            decoration: ruleInput(row['hint'], accent),
          ));
        },
    );
    return ReaderTheme(config: config, child: Material(
      color: Color(config['card'] ?? config['background']),
      child: !card ? fields : NotificationListener<ScrollMetricsNotification>(
        onNotification: (event) {
          if (event.depth == 0) {
            final height = event.metrics.viewportDimension + event.metrics.maxScrollExtent;
            if (height.isFinite && height > 0) _channel.invokeMethod('height', height.ceil());
          }
          return false;
        },
        child: Align(alignment: Alignment.topCenter, child: fields),
      ),
    ));
  }
}

RegExp _syntaxPattern(Iterable<List> rules) =>
    RegExp(rules.map((entry) => '(${entry.first})').join('|'));

class CodeEditorPanel extends StatefulWidget {
  const CodeEditorPanel({super.key});

  @override
  State<CodeEditorPanel> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditorPanel> {
  static const _editor = MethodChannel('funread/codeEditor');
  _CodeController? _input;
  Map? _config;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _editor.invokeMapMethod('config'))!;
      if (!mounted) return;
      if (config['save'] != null) {
        await precacheImage(MemoryImage(config['save']), context);
        if (!mounted) return;
      }
      final rules = List<List>.from(config['syntax']);
      final input = _CodeController(config['code'], _syntaxPattern(rules),
        [for (final rule in rules) Color(rule.last)], null);
      setState(() {
        _input = input;
        _config = config;
        _error = null;
      });
    } on Exception catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    try {
      await _editor.invokeMethod<void>('save', _input!.text);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message ?? error.code;
      });
    }
  }

  @override
  void dispose() {
    _input?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    }
    final readOnly = config['save'] == null;
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(children: [
        SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
          elevation: 0, title: Text(readOnly ? 'code view' : 'code edit'), actions: [
            if (!readOnly) IconButton(tooltip: config['labels']['save'],
              icon: ImageIcon(MemoryImage(config['save'])), onPressed: _save),
          ])),
        Expanded(child: TextField(
          controller: _input, focusNode: _input!.focus, readOnly: readOnly,
          inputFormatters: const [SourceIndent()], autocorrect: false, enableSuggestions: false,
          expands: true, maxLines: null, textAlignVertical: TextAlignVertical.top,
          style: TextStyle(fontSize: 18, color: Color(config['text'])),
          cursorColor: Color(config['accent']),
          decoration: InputDecoration(border: InputBorder.none, contentPadding: const EdgeInsets.all(12),
            errorText: _error),
        )),
      ]),
    ));
  }
}

class _CodeController extends TextEditingController {
  _CodeController(String value, this.pattern, this.colors, this.mode) : super(text: value);
  final RegExp pattern;
  final List<Color> colors;
  final String? mode;
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (colors.isEmpty || (withComposing && !value.composing.isCollapsed)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    var offset = 0;
    final spans = <TextSpan>[];
    for (final match in pattern.allMatches(text)) {
      if (match.start > offset) spans.add(TextSpan(text: text.substring(offset, match.start)));
      var group = 1;
      while (group < colors.length && match[group] == null) {
        group++;
      }
      final color = colors[group - 1];
      spans.add(TextSpan(text: match[0], style: TextStyle(color: color)));
      offset = match.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: spans);
  }
}

class SourceIndent extends TextInputFormatter {
  const SourceIndent();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final selection = oldValue.selection;
    final text = oldValue.text;
    if (!selection.isValid || selection.start >= text.length ||
        newValue.text.length != text.length - (selection.end - selection.start) + 1 ||
        newValue.text[selection.start] != '\n') {
      return newValue;
    }
    final start = selection.start;
    var i = start - 1;
    var depth = 0;
    var last = true;
    while (i >= 0 && text[i] != '\n') {
      final char = text[i--];
      if (char == ' ' || char == '\t') continue;
      if (last && '{+-*/='.contains(char)) depth--;
      last = false;
      if (char == '(') depth--;
      if (char == ')') depth++;
    }
    var indent = '';
    if (i >= 0) {
      final begin = ++i;
      while (i < selection.end) {
        if (text[start] != '\n' && text[i] == '/' && i + 1 < selection.end) {
          i += 2;
          break;
        }
        if (text[i] != ' ' && text[i] != '\t') break;
        i++;
      }
      indent = text.substring(begin, i);
    }
    if (depth < 0) indent += '\t';
    if (indent.isEmpty) return newValue;
    return TextEditingValue(
      text: newValue.text.replaceRange(start + 1, start + 1, indent),
      selection: TextSelection.collapsed(offset: start + 1 + indent.length),
    );
  }
}
