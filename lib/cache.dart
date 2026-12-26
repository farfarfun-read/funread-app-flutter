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
  Map _header = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'header') {
        setState(() => _header = call.arguments);
      } else if (call.method == 'rows') {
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
      final state = (await _channel.invokeMapMethod('ready'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _header = state;
        _books = List<Map>.from(state['rows']);
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _send(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _menu(BuildContext anchor, String kind) async {
    try {
      final labels = _config!['labels'];
      final items = kind == 'download'
          ? <Map>[{'id': 0, 'title': labels['after']}, {'id': 1, 'title': labels['all']}]
          : await _channel.invokeListMethod<Map>(kind);
      if (!anchor.mounted || items == null) return;
      final id = await readerActionMenu(anchor, items);
      if (!mounted || id == null) return;
      if (kind == 'download') {
        await _send('download', id == 1);
      } else {
        await _send(kind == 'groups' ? 'group' : 'action', id);
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  AppBar _toolbar(Map config) {
    final labels = config['labels'];
    final running = _header['running'] == true;
    return AppBar(
      leadingWidth: 48, titleSpacing: 8,
      leading: BackButton(onPressed: () => _send('back')),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(labels['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(_header['subtitle'], maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal)),
      ]),
      actions: [
        Builder(builder: (anchor) => IconButton(
          tooltip: labels[running ? 'stop' : 'download'],
          icon: ImageIcon(MemoryImage(config[running ? 'stop' : 'start'])),
          onPressed: () => _send('download', false),
          onLongPress: () => _menu(anchor, 'download'),
        )),
        Builder(builder: (anchor) => IconButton(
          tooltip: labels['group'], icon: ImageIcon(MemoryImage(config['groupIcon'])),
          onPressed: () => _menu(anchor, 'groups'),
        )),
        Builder(builder: (anchor) => IconButton(
          tooltip: labels['more'], icon: const Icon(Icons.more_vert),
          onPressed: () => _menu(anchor, 'menu'),
        )),
      ],
    );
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
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      appBar: _toolbar(config),
      body: DefaultTextStyle(
        style: TextStyle(fontSize: 14, height: 1.35, color: Color(config['text'])),
        child: ListView.builder(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          itemCount: _books.length, itemBuilder: _row,
        ),
      ),
    ));
  }
}
