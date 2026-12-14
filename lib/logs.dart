import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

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
