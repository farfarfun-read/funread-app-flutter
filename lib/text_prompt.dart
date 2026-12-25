import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class TextPromptPanel extends StatefulWidget {
  const TextPromptPanel({super.key});

  @override
  State<TextPromptPanel> createState() => _TextPromptState();
}

class _TextPromptState extends State<TextPromptPanel> {
  static const _channel = MethodChannel('funread/textPrompt');
  final _input = TextEditingController();
  final _options = <String>[];
  Map? _config;
  bool _append = false;
  bool _expanded = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = (await _channel.invokeMapMethod('config'))!;
      if (c['initial'] == null) return;
      if (!mounted) return;
      setState(() {
        _config = c;
        _input.text = c['initial'];
        _options.addAll((c['options'] as List).cast<String>());
        _error = null;
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _send(String method, [String? option]) async {
    if (_busy) return;
    _busy = true;
    try {
      await _channel.invokeMethod<void>(method, method == 'save'
        ? {'value': _input.text, 'append': _append} : option);
      if (!mounted) return;
      if (method == 'delete' || method == 'extra') {
        setState(() {
          if (method == 'delete') _options.remove(option);
          _busy = false;
        });
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message ?? error.code;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _config;
    if (c == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    }
    final labels = c['labels'];
    final text = TextStyle(color: Color(c['text']), fontSize: 16, letterSpacing: 0);
    final accent = Color(c['accent']);
    final bool password = c['password'];
    final query = _input.text.toLowerCase();
    final matches = _expanded ? _options.where((value) {
      final name = value.toLowerCase();
      return name.startsWith(query) || name.split(' ').any((word) => word.startsWith(query));
    }).toList() : const <String>[];
    Widget action(String key, String method) => TextButton(
      onPressed: () => _send(method),
      child: Text((labels[key] as String).toUpperCase(), style: TextStyle(color: accent)),
    );
    return ReaderTheme(config: c, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _send('dismiss'))),
      Padding(padding: MediaQuery.viewInsetsOf(context), child: Center(child: FractionallySizedBox(
        widthFactor: .95, child: Material(color: Color(c['card']), borderRadius: BorderRadius.circular(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(labels['title'], style: text.copyWith(fontSize: 20, fontWeight: FontWeight.w500))),
                if (c['message'] != '') Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                  child: Text(c['message'], style: text)),
                if (c['customGroup']) SwitchListTile(
                  contentPadding: EdgeInsets.zero, title: Text(labels['add'], style: text),
                  subtitle: Text(labels['summary'], style: TextStyle(color: Color(c['secondary']))),
                  activeThumbColor: accent, value: _append, onChanged: (value) => setState(() => _append = value),
                ),
                TextField(
                  controller: _input, style: text.copyWith(fontSize: 18), cursorColor: accent,
                  obscureText: password, enableSuggestions: !password, autocorrect: false,
                  enableIMEPersonalizedLearning: !password, maxLines: password ? 1 : null,
                  decoration: InputDecoration(hintText: c['hint'],
                    focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2))),
                  onTap: () => setState(() => _expanded = true),
                  onChanged: _options.isEmpty ? null : (_) => setState(() => _expanded = true),
                ),
                if (matches.isNotEmpty) ConstrainedBox(constraints: const BoxConstraints(maxHeight: 180),
                  child: ListView.builder(primary: false, shrinkWrap: true, padding: EdgeInsets.zero,
                    itemCount: matches.length, itemBuilder: (context, index) {
                      final value = matches[index];
                      return ListTile(contentPadding: EdgeInsets.zero,
                        title: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: text),
                        onTap: () => setState(() {
                          _input.value = TextEditingValue(text: value,
                            selection: TextSelection.collapsed(offset: value.length));
                          _expanded = false;
                        }),
                        trailing: c['deletable'] ? IconButton(icon: const Icon(Icons.close),
                          tooltip: labels['delete'], onPressed: () => _send('delete', value)) : null,
                      );
                    }),
                ),
                if (_error != null) Text(_error!, style: text),
              ]))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Wrap(alignment: WrapAlignment.end, children: [
                if (labels['extra'] != null) action('extra', 'extra'),
                if (c['cancel']) action('cancel', 'cancel'),
                action('ok', 'save'),
              ])),
          ]),
        ),
      ))),
    ]));
  }
}
