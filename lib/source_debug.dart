import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/sourceDebug');

class SourceDebugScreen extends StatefulWidget {
  const SourceDebugScreen({super.key});

  @override
  State<SourceDebugScreen> createState() => _SourceDebugScreenState();
}

class _SourceDebugScreenState extends State<SourceDebugScreen> {
  Map? _config;
  final _query = TextEditingController();
  final _focus = FocusNode();
  String _explore = '系统::http://xxx';
  final _logs = <Map>[];
  final _state = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() => _state['help'] = _focus.hasFocus));
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'help' && call.arguments == false) _focus.unfocus();
      setState(() {
        switch (call.method) {
          case 'choices':
            _setChoices(call.arguments);
          case 'append':
            _logs.add(call.arguments);
          case 'clear':
            _logs.clear();
          default:
            _state[call.method] = call.arguments;
        }
      });
    });
    _load();
  }

  Future<void> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (!mounted) return;
    final initial = await _channel.invokeMapMethod<String, dynamic>('ready');
    if (!mounted || initial == null) return;
    setState(() {
      _config = config;
      _logs.addAll((initial.remove('logs') as List).cast<Map>());
      _state.addAll(initial);
      _setChoices(initial['choices']);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _setChoices(List choices) {
    _state['choices'] = choices;
    _explore = choices.isEmpty ? '系统::http://xxx' : choices.first[1];
  }

  void _submit(String key) {
    if (key.trim().isEmpty) return;
    _query.value = TextEditingValue(text: key, selection: TextSelection.collapsed(offset: key.length));
    _focus.unfocus();
    setState(() => _state['help'] = false);
    _channel.invokeMethod('search', key);
  }

  Future<void> _choose() async {
    final List choices = _state['choices'];
    if (choices.isEmpty) return;
    final index = await _channel.invokeMethod<int>('pickOption', {
      'title': '选择发现', 'items': [for (final choice in choices) choice[0]],
    });
    if (!mounted || index == null || !identical(choices, _state['choices'])) return;
    _explore = choices[index][1];
    _submit(_explore);
  }

  void _shortcut(String name, String label) {
    final query = _query.text;
    switch (name) {
      case 'info':
        _submit(query);
      case 'toc':
      case 'content':
        final prefix = name == 'toc' ? '++' : '--';
        if (query.trim().isEmpty || query.length <= 2) {
          _query.value = TextEditingValue(text: prefix, selection: const TextSelection.collapsed(offset: 2));
          _focus.requestFocus();
        } else {
          _submit(query.startsWith(prefix) ? query : '$prefix$query');
        }
      default:
        _submit(label);
    }
  }

  Widget _button(String name, String label) {
    final config = _config!;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: Color(config['button']),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          highlightColor: Color(config['press']),
          onTap: () => _shortcut(name, label),
          onLongPress: name == 'explore' ? _choose : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: Color(config['text']))),
          ),
        ),
      ),
    );
  }

  Widget _help() => SingleChildScrollView(
    child: ColoredBox(
      color: Color(_config!['background']),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle(
          style: TextStyle(fontSize: 14, color: Color(_config!['secondary'])),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('调试搜索>>输入关键字，如：'),
              Row(children: [
                Flexible(child: _button('keyword', _state['keyword'])),
                _button('system', '系统'),
              ]),
              const Text('调试发现>>输入发现URL，如：'),
              _button('explore', _explore),
              const Text('调试详情页>>输入详情页URL，如：'),
              _button('info', 'https://m.qidian.com/book/1015609210'),
              const Text('调试目录页>>输入目录页URL，如：'),
              _button('toc', '++https://www.zhaishuyuan.com/read/30394'),
              const Text('调试正文页>>输入正文页URL，如：'),
              _button('content', '--https://www.zhaishuyuan.com/chapter/30394/20940996'),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final Map labels = config['labels'];
    final bool book = config['book'];
    final actions = Map<String, String>.from(config['actions']);
    void action(String name) => _channel.invokeMethod('action', name);
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      appBar: AppBar(
        leading: BackButton(onPressed: () => _channel.invokeMethod('back')),
        titleSpacing: book ? 0 : null,
        title: book ? ReaderSearchField(config: config, controller: _query,
          focusNode: _focus, onSubmitted: _submit, onChanged: (_) {}) : Text(labels['title']),
        actions: [
          if (book) IconButton(tooltip: labels['scan'], onPressed: () => action('scan'),
            icon: ImageIcon(MemoryImage(config['scanIcon']))),
          PopupMenuButton<String>(tooltip: labels['more'], onSelected: action, itemBuilder: (_) => [
            for (final item in actions.entries) PopupMenuItem(value: item.key, child: Text(item.value)),
          ]),
        ],
      ),
      body: SafeArea(top: false, child: Stack(children: [
        ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: _logs.length,
          itemBuilder: (_, i) => _LogEntry(key: ObjectKey(_logs[i]), entry: _logs[i]),
        ),
        if (_state['loading'] == true)
          Positioned(top: 6, left: 0, right: 0, child: Center(
            child: SizedBox.square(dimension: 36,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(config['accent']))),
          )),
        if (_state['help'] == true) _help(),
      ])),
    ));
  }
}

class _LogEntry extends StatefulWidget {
  const _LogEntry({super.key, required this.entry});
  final Map entry;

  @override
  State<_LogEntry> createState() => _LogEntryState();
}

class _LogEntryState extends State<_LogEntry> {
  final _taps = <TapGestureRecognizer>[];
  final _spans = <TextSpan>[];

  @override
  void initState() {
    super.initState();
    final String text = widget.entry['text'];
    var offset = 0;
    for (final link in widget.entry['links'] as List) {
      final int start = link[0], end = link[1];
      final tap = TapGestureRecognizer()..onTap = () => _channel.invokeMethod('link', link[2]);
      _taps.add(tap);
      _spans.add(TextSpan(text: text.substring(offset, start)));
      _spans.add(TextSpan(text: text.substring(start, end), recognizer: tap,
        style: const TextStyle(color: Colors.blue, decoration: TextDecoration.underline)));
      offset = end;
    }
    _spans.add(TextSpan(text: text.substring(offset)));
  }

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(child: Text.rich(TextSpan(children: _spans)));
}
