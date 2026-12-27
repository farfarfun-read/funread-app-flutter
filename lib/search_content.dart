import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/searchContent');

class SearchContentScreen extends StatefulWidget {
  const SearchContentScreen({super.key});

  @override
  State<SearchContentScreen> createState() => _SearchContentScreenState();
}

class _SearchContentScreenState extends State<SearchContentScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  Map? _config;
  bool _replace = false;
  bool _running = false;
  bool _empty = false;
  bool _failed = false;
  int _count = 0;
  int _revision = 0;
  int _position = 0;
  int _jump = 0;

  String label(String key) => _config!['labels'][key];
  Color color(String key) => Color(_config![key]);

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted || call.method != 'progress') return;
      final data = call.arguments;
      if ((data['revision'] as int) < _revision) return;
      setState(() {
        if (_revision != data['revision']) _position = 0;
        _revision = data['revision'];
        _count = data['size'];
        _running = data['running'];
        _empty = data['empty'];
      });
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final data = (await _channel.invokeMapMethod('ready'))!;
      if (!mounted) return;
      setState(() {
        _failed = false;
        _config = config;
        _input.text = data['query'];
        if (_revision <= data['revision']) {
          _count = data['size'];
          _position = (data['position'] as int).clamp(0, _count);
          _revision = data['revision'];
          _running = data['running'] == true;
          _empty = data['empty'] == true;
        }
        _replace = data['replace'];
      });
      if (data['fresh']) {
        if (_input.text.trim().isEmpty) {
          _focus.requestFocus();
        } else {
          _submit();
        }
      }
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _send(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod(method, args);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
      }
    }
  }

  void _submit() {
    if (_input.text.trim().isEmpty) return;
    _focus.unfocus();
    _send('search', _input.text);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || _config == null) {
      return Scaffold(body: Center(child: _failed
          ? IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator()));
    }
    final dark = readerBrightness(color('primary')) == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black87;
    final bar = color('bar');
    final barText = readerBrightness(bar) == Brightness.dark ? Colors.white : Colors.black87;
    Widget arrow(bool up) => SizedBox.square(dimension: 36, child: IconButton(
      tooltip: label(up ? 'top' : 'bottom'),
      padding: EdgeInsets.zero,
      onPressed: () => setState(() {
        _position = up ? 0 : _count;
        _jump++;
      }),
      icon: Icon(up ? Icons.arrow_drop_up : Icons.arrow_drop_down, color: barText),
    ));
    return ReaderTheme(config: _config!, child: Scaffold(
      backgroundColor: color('background'),
      appBar: AppBar(
        leading: const BackButton(onPressed: SystemNavigator.pop),
        title: TextField(
          controller: _input, focusNode: _focus, onSubmitted: (_) => _submit(),
          textInputAction: TextInputAction.search, style: TextStyle(color: fg, fontSize: 14),
          decoration: InputDecoration(
            filled: true, fillColor: const Color(0x10000000), hintText: label('search'),
            hintStyle: TextStyle(color: fg.withValues(alpha: .65)), isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(35), borderSide: BorderSide.none),
            suffixIconConstraints: const BoxConstraints(maxWidth: 34, maxHeight: 30),
            suffixIcon: ValueListenableBuilder(
              valueListenable: _input,
              builder: (_, value, _) => value.text.isEmpty ? const SizedBox.shrink() : IconButton(
                padding: EdgeInsets.zero, icon: Icon(Icons.close, color: fg, size: 18),
                onPressed: () { _input.clear(); _focus.requestFocus(); },
              ),
            ),
          ),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.search), tooltip: label('search'), onPressed: _submit),
          PopupMenuButton<bool>(
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: !_replace, checked: _replace, child: Text(label('replace'))),
            ],
            onSelected: (enabled) {
              setState(() => _replace = enabled);
              _send('replace', enabled);
            },
          ),
        ],
      ),
      body: SafeArea(top: false, child: Column(children: [
        SizedBox(height: 2, child: _running ? LinearProgressIndicator(color: color('accent')) : null),
        Expanded(child: _empty
            ? Align(alignment: AlignmentDirectional.topStart,
                child: Padding(padding: const EdgeInsets.all(12), child: Text(label('empty'))))
            : _results()),
        Material(color: bar, elevation: 5, child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Expanded(child: InkWell(
              onTap: _focus.requestFocus,
              child: Container(
                height: 36, padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: AlignmentDirectional.centerStart,
                child: Text('${label('count')}: $_count', style: TextStyle(fontSize: 12, color: barText)),
              ),
            )),
            arrow(true), arrow(false),
          ]),
        )),
      ])),
      floatingActionButton: !_running ? null : Padding(
        padding: const EdgeInsets.only(bottom: 36),
        child: FloatingActionButton(onPressed: () => _send('stop'), backgroundColor: color('accent'),
            child: const Icon(Icons.stop)),
      ),
    ));
  }

  Widget _results() {
    const center = ValueKey('selection');
    Widget hit(int index) => _SearchHit(
      key: ValueKey((_revision, index)), index: index, revision: _revision,
      color: color('text'), retry: label('retry'),
      accent: color('accent'), ink: _config!['ink'] == true,
      open: () => _send('open', {'revision': _revision, 'index': index}),
    );
    return CustomScrollView(
      key: ValueKey((_revision, _position, _jump)), center: center,
      anchor: _position == _count && _count > 0 ? 1 : 0,
      slivers: [
        if (_position > 0) SliverList.builder(
          itemCount: _position, itemBuilder: (_, i) => hit(_position - i - 1)),
        SliverList.builder(key: center,
          itemCount: _count - _position, itemBuilder: (_, i) => hit(_position + i)),
      ],
    );
  }
}

class _SearchHit extends StatefulWidget {
  const _SearchHit({super.key, required this.index, required this.revision, required this.color,
    required this.retry, required this.open, required this.ink, required this.accent});
  final bool ink;
  final Color accent;
  final int index;
  final int revision;
  final String retry;
  final Color color;
  final VoidCallback open;
  @override
  State<_SearchHit> createState() => _SearchHitState();
}

class _SearchHitState extends State<_SearchHit> {
  Future<Map?> _read() => _channel.invokeMapMethod('row', {
    'revision': widget.revision, 'index': widget.index,
  });
  late Future<Map?> _row = _read();

  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(
    future: _row,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return IconButton(onPressed: () => setState(() { _row = _read(); }),
            icon: const Icon(Icons.refresh), tooltip: widget.retry);
      }
      final row = snapshot.data;
      if (row == null) return const SizedBox(height: 64);
      final text = row['text'] as String;
      final start = row['start'] as int;
      final end = start + (row['length'] as int);
      final mark = widget.ink
          ? const TextStyle(decoration: TextDecoration.underline)
          : TextStyle(color: widget.accent);
      return InkWell(onTap: widget.open, child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.all(12), child: Text.rich(TextSpan(
            style: TextStyle(fontSize: 14, color: widget.color,
                fontWeight: row['current'] ? FontWeight.bold : FontWeight.normal),
            children: [
              TextSpan(text: row['title'], style: mark),
              TextSpan(text: '\n${text.substring(0, start)}'),
              TextSpan(text: text.substring(start, end), style: mark),
              TextSpan(text: text.substring(end)),
            ],
          ))),
          const ReaderDivider(),
        ],
      ));
    },
  );
}
