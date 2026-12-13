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
  final _logs = <Map>[];
  final _state = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      setState(() {
        switch (call.method) {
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
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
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
          onTap: () => _channel.invokeMethod('shortcut', name),
          onLongPress: name == 'explore' ? () => _channel.invokeMethod('shortcut', 'choose') : null,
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
              _button('explore', _state['explore']),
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
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: SafeArea(top: false, child: Stack(children: [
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
