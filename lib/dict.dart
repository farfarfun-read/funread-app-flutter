import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/dict');

class DictPanel extends StatefulWidget {
  const DictPanel({super.key});

  @override
  State<DictPanel> createState() => _DictState();
}

class _DictState extends State<DictPanel> {
  final _content = GlobalKey();
  final _links = <TapGestureRecognizer>[];
  Map? _config;
  List<String> _rules = [];
  int _selected = -1;
  int _height = 0;
  int _request = 0;
  bool _loading = false;
  TextSpan _result = const TextSpan();

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'result' && call.arguments['request'] == _request) {
        _display(List<Map>.from(call.arguments['parts']));
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      _config = await _channel.invokeMapMethod('config');
      final rules = await _channel.invokeListMethod<String>('rules');
      if (!mounted) return;
      setState(() => _rules = rules!);
      if (_rules.isNotEmpty) _search(0);
    } on PlatformException catch (error) {
      _display([{'text': error.message ?? error.code}]);
    }
  }

  Future<void> _search(int index) async {
    if (_selected == index) return;
    final request = ++_request;
    _selected = index;
    _clearLinks();
    setState(() {
      _loading = true;
      _result = const TextSpan();
    });
    try {
      await _channel.invokeMethod('search', {'index': index, 'request': request});
    } on PlatformException catch (error) {
      if (request == _request) _display([{'text': error.message ?? error.code}]);
    }
  }

  void _clearLinks() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _clearLinks();
    super.dispose();
  }

  TextSpan _part(Map part) {
    final link = part['link'];
    if (link != null) {
      final request = _request;
      _links.add(TapGestureRecognizer()..onTap = () =>
        _channel.invokeMethod('link', {'index': link, 'request': request}));
    }
    return TextSpan(
      text: part['text'],
      recognizer: link == null ? null : _links.last,
      style: TextStyle(
        color: part['color'] == null ? null : Color(part['color']),
        backgroundColor: Color(part['background'] ?? 0),
        fontSize: part['size'],
        fontWeight: part['bold'] == true ? FontWeight.bold : null,
        fontStyle: part['italic'] == true ? FontStyle.italic : null,
        decorationColor: part['color'] == null ? null : Color(part['color']),
        decoration: TextDecoration.combine([
          if (part['underline'] == true) TextDecoration.underline,
          if (part['strike'] == true) TextDecoration.lineThrough,
        ]),
      ),
    );
  }

  void _display(List<Map> parts) {
    if (!mounted) return;
    _clearLinks();
    setState(() {
      _loading = false;
      _result = TextSpan(children: parts.map(_part).toList());
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return Text.rich(_result);
    const header = 64.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = _content.currentContext?.size;
      if (size == null) return;
      final height = (header + size.height).ceil();
      if (_height != height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    final accent = Color(config['accent']);
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Column(children: [
        SizedBox(height: header, child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _rules.isEmpty ? null : DefaultTabController(length: _rules.length, child: TabBar(
            indicatorColor: accent, labelColor: Color(config['text']), unselectedLabelColor: Color(config['secondary']),
            isScrollable: _rules.length > 4, onTap: _search,
            tabs: [for (final name in _rules) Tab(child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: _rules.length > 4 ? 40 : 0),
              child: Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
            ))],
          )),
        )),
        Expanded(child: Stack(alignment: Alignment.topCenter, children: [
          SingleChildScrollView(child: Container(
            key: _content, width: double.infinity, constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.all(16), alignment: Alignment.centerLeft,
            child: Text.rich(_result, style: TextStyle(fontSize: 14, height: 1.35, color: Color(config['secondary']))),
          )),
          if (_loading) SizedBox.square(dimension: 60, child: Center(
            child: CircularProgressIndicator(color: accent, strokeWidth: 3),
          )),
        ])),
      ]),
    ));
  }
}
