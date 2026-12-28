import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'document.dart';
import 'app_labels.dart';
import 'diagnostics.dart';
import 'reader_theme.dart';

class DiagnosticLog extends StatefulWidget {
  const DiagnosticLog({super.key, required this.crash, required this.log});
  final bool crash;
  final Diagnostics log;

  @override
  State<DiagnosticLog> createState() => _DiagnosticLogState();
}

class _DiagnosticLogState extends State<DiagnosticLog> {
  @override
  Widget build(BuildContext context) {
    final crash = widget.crash;
    final rows = List<String>.of(crash ? widget.log.crashes : widget.log.events);
    return Scaffold(
      appBar: AppBar(
        title: Text(crash ? context.label('crash_log', '崩溃日志') : context.label('log', '日志')),
        actions: [
          TextButton(
            onPressed: rows.isEmpty ? null : () {
              try {
                setState(() => widget.log.clear(crash));
              } catch (error) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
              }
            },
            child: Text(context.label('clear', '清除')),
          ),
        ],
      ),
      body: rows.isEmpty ? Center(child: Text(context.label('empty', '空'))) : ListView.builder(
        itemCount: rows.length,
        itemBuilder: (_, index) => ListTile(
          title: Text(rows[index].split('\n').first),
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(scrollable: true, content: SelectableText(rows[index])),
          ),
        ),
      ),
    );
  }
}

const _channel = MethodChannel('funread/logs');

class LogsPanel extends StatefulWidget {
  const LogsPanel({super.key});

  @override
  State<LogsPanel> createState() => _LogsState();
}

class _LogsState extends State<LogsPanel> {
  final _content = GlobalKey();
  final _links = <(int, int), TapGestureRecognizer>{};
  Map? _config;
  List<Map> _rows = [];
  int _height = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') _display(List<Map>.from(call.arguments));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      _config = await _channel.invokeMapMethod('config');
      _display((await _channel.invokeListMethod<Map>('ready'))!);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _releaseLinks() {
    for (final recognizer in _links.values) {
      recognizer.dispose();
    }
    _links.clear();
  }

  void _display(List<Map> rows) {
    if (!mounted) return;
    _releaseLinks();
    setState(() {
      _rows = rows;
      _failed = false;
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _releaseLinks();
    super.dispose();
  }

  Widget _message(int index, Map row) {
    final text = row['message'] as String;
    final links = row['links'] as List;
    final parts = <TextSpan>[];
    var offset = 0;
    for (var i = 0; i < links.length; i++) {
      final int start = links[i][0], end = links[i][1];
      if (offset < start) parts.add(TextSpan(text: text.substring(offset, start)));
      final tap = _links.putIfAbsent((index, i), () => TapGestureRecognizer()
        ..onTap = () => _channel.invokeMethod('link', {'row': index, 'link': i}));
      parts.add(TextSpan(text: text.substring(start, end), recognizer: tap,
        style: TextStyle(color: Color(_config!['accent']), decoration: TextDecoration.underline)));
      offset = end;
    }
    if (offset < text.length) parts.add(TextSpan(text: text.substring(offset)));
    return SelectionArea(child: Text.rich(TextSpan(children: parts)));
  }

  Widget _row(int index) {
    final row = _rows[index];
    final crash = _config!['crash'] as bool;
    return InkWell(
      onTap: crash || row['error'] == true
        ? () => _channel.invokeMethod('open', crash ? row['message'] : index) : null,
      child: Padding(padding: const EdgeInsets.all(6), child: crash
        ? Text(row['message'], maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(row['time']), _message(index, row),
          ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_failed) return Material(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh)));
    if (config == null) return const SizedBox.shrink();
    final title = config['listTitle'] as String?;
    if (title != null) {
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        textStyle: TextStyle(color: Color(config['secondary']), fontSize: 14, height: 1.35, letterSpacing: 0),
        child: Column(children: [
          SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
            elevation: 0, title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis))),
          Expanded(child: Scrollbar(child: ListView.builder(padding: EdgeInsets.zero,
            itemCount: _rows.length, itemBuilder: (_, i) => _message(i, _rows[i])))),
        ]),
      ));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = _content.currentContext?.size;
      if (size == null) return;
      final height = (kToolbarHeight + size.height).ceil();
      if (height != _height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    final color = Color(config[config['crash'] ? 'text' : 'secondary']);
    return Material(
      color: Color(config['background']),
      textStyle: TextStyle(color: color, fontSize: 14, height: config['crash'] ? 1.45 : 1.35),
      child: Column(children: [
        ReaderListBar(config: config, action: config['labels']['clear'], onAction: () => _channel.invokeMethod('clear')),
        Expanded(child: Scrollbar(child: SingleChildScrollView(child: Column(
          key: _content, mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
          children: List.generate(_rows.length, _row),
        )))),
      ]),
    );
  }
}

class PlainTextPanel extends StatefulWidget {
  const PlainTextPanel({super.key});

  @override
  State<PlainTextPanel> createState() => _PlainTextState();
}

class _PlainTextState extends State<PlainTextPanel> {
  static const _panel = MethodChannel('funread/plainText');
  int? _seconds;

  @override
  void initState() {
    super.initState();
    _panel.setMethodCallHandler((call) async {
      if (call.method == 'seconds' && mounted) setState(() => _seconds = call.arguments as int);
    });
  }

  @override
  void dispose() {
    _panel.setMethodCallHandler(null);
    super.dispose();
  }

  late Future<Map?> _config = _panel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    if (snapshot.hasError) {
      return Material(child: Center(child: TextButton(
        onPressed: () => setState(() => _config = _panel.invokeMapMethod('config')),
        child: Text(snapshot.error.toString()),
      )));
    }
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final seconds = _seconds ?? config['seconds'] ?? 0;
    return ReaderTheme(config: config, child: Material(color: Color(config['background']), child: Column(children: [
      SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
        elevation: 0, title: Text(config['title'], overflow: TextOverflow.ellipsis),
        actions: [
          if (seconds > 0) Center(child: Badge(
            backgroundColor: Color(config['accent']), label: Text('$seconds'),
          )),
          TextButton(onPressed: () => _panel.invokeMethod<void>('close'),
            child: Text((config['labels']['close'] as String).toUpperCase(), style: TextStyle(
              color: readerBrightness(Color(config['primary'])) == Brightness.dark ? Colors.white : Colors.black87,
            ))),
        ])),
      if (config['content'] != null)
        Expanded(child: ReaderDocument(link: (url) => _panel.invokeMethod<void>('link', url), content: config['content'],
          markdown: config['markdown'], color: Color(config['secondary'])))
      else
        Expanded(child: SizedBox(width: double.infinity, child: Scrollbar(child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: SelectableText(String.fromCharCodes((config['units'] as List).cast<int>()),
          style: TextStyle(fontSize: 14, color: Color(config['secondary']), letterSpacing: 0, height: 1.35)),
      )))),
    ])));
  });
}
