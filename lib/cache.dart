import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/cache');

class CacheScreen extends StatefulWidget {
  const CacheScreen({super.key});

  @override
  State<CacheScreen> createState() => _CacheState();
}

class _CacheState extends State<CacheScreen> {
  Map? _config;
  List<Map> _books = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') {
        setState(() => _books = List<Map>.from(call.arguments));
      } else if (call.method == 'row') {
        final index = _books.indexWhere((book) => book['url'] == call.arguments['url']);
        if (index >= 0) setState(() => _books[index] = call.arguments);
      }
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      final books = await _channel.invokeListMethod<Map>('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _books = books!.toList();
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _send(String method, String url) async {
    try {
      await _channel.invokeMethod<void>(method, url);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Widget _row(BuildContext context, int index) {
    final book = _books[index];
    final config = _config!;
    final String url = book['url'];
    final String action = book['running'] ? 'stop' : 'start';
    final secondary = Color(config['secondary']);
    final int total = book['total'];
    final int? progress = book['progress'];
    return Padding(key: ValueKey(url), padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final key in ['name', 'author', 'status'])
              Text(book[key], maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                style: key == 'status' ? TextStyle(color: secondary) : null),
          ])),
          if (!book['local']) SizedBox.square(dimension: 36, child: IconButton(
            tooltip: config['labels'][action], padding: const EdgeInsets.all(6),
            icon: ImageIcon(MemoryImage(config[action]), color: Color(config['text'])),
            onPressed: () => _send('toggle', url),
          )),
          InkWell(onTap: () => _send('export', url), child: Semantics(button: true,
            child: Padding(padding: const EdgeInsets.all(10), child: Text(config['labels']['export'])))),
        ]),
        if (book['message'] != null)
          Text(book['message'], style: TextStyle(color: secondary))
        else if (progress != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: LinearProgressIndicator(
            color: Color(config['accent']), value: total <= 0 ? 0 : (progress / total).clamp(0.0, 1.0),
          )),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      textStyle: TextStyle(fontSize: 14, height: 1.35, color: Color(config['text'])),
      child: ListView.builder(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        itemCount: _books.length, itemBuilder: _row,
      ),
    ));
  }
}
