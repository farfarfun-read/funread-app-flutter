import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class SearchScopePanel extends StatefulWidget {
  const SearchScopePanel({super.key});

  @override
  State<SearchScopePanel> createState() => _ScopeState();
}

class _ScopeState extends State<SearchScopePanel> {
  static const _channel = MethodChannel('funread/searchScope');
  final _selected = <String>{};
  final _filter = TextEditingController();
  List<String> _groups = [];
  List<Map> _sources = [];
  Map? _source, _config;
  bool _single = false, _searching = false;
  int _request = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'sources' && _single &&
          call.arguments['request'] == _request && call.arguments['query'] == _filter.text) {
        setState(() => _sources = List<Map>.from(call.arguments['items']));
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      final groups = await _channel.invokeListMethod<String>('groups');
      if (!mounted) return;
      setState(() {
        _config = config;
        _groups = groups!;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _filter.dispose();
    super.dispose();
  }

  void _query() {
    setState(() => _sources = []);
    _channel.invokeMethod('query', {'query': _single ? _filter.text : null, 'request': ++_request});
  }

  void _finish(String key) {
    _request++;
    if (key == 'cancel') {
      _channel.invokeMethod('cancel');
    } else if (key == 'all' || _single) {
      _channel.invokeMethod('ok', {'source': key == 'all' ? '' : _source?['key'] ?? ''});
    } else {
      _channel.invokeMethod('ok', {'groups': _selected.toList()});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final c = _config;
    if (c == null) return const SizedBox.shrink();
    final accent = Color(c['accent']), text = Color(c['text']);
    String label(String key) => c['labels'][key];
    Widget mode(bool single) {
      final active = single == _single;
      final foreground = readerBrightness(accent) == Brightness.dark ? Colors.white : Colors.black;
      return Expanded(child: Semantics(selected: active, button: true, child: InkWell(
        onTap: () {
          if (active) return;
          setState(() => _single = single);
          _query();
        },
        child: Container(alignment: Alignment.center, margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.all(5), decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2), color: active ? accent : null,
            border: Border.all(width: 2, color: active ? accent : text)),
          child: Text(label(single ? 'source' : 'group'), maxLines: 1,
            style: TextStyle(color: active ? foreground : text, fontSize: 14))),
      )));
    }

    Widget action(String key) => Padding(padding: const EdgeInsetsDirectional.only(end: 16),
      child: Semantics(button: true, child: InkWell(onTap: () => _finish(key), child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(label(key), style: TextStyle(color: key == 'cancel' ? Color(c['secondary']) : accent)),
      ))));
    final list = Scrollbar(child: ListView.builder(
      key: ValueKey(_single), padding: EdgeInsets.zero,
      itemCount: _single ? _sources.length : _groups.length,
      itemBuilder: (_, i) {
        final String title = _single ? _sources[i]['name'] : _groups[i];
        final checked = _selected.contains(title);
        void choose() => setState(() {
          if (_single) {
            _source = _sources[i];
          } else if (checked) {
            _selected.remove(title);
          } else {
            _selected.add(title);
          }
        });
        return MergeSemantics(child: InkWell(onTap: choose, child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            SizedBox.square(dimension: 32, child: _single
              ? Radio<String>(value: _sources[i]['url'], activeColor: accent)
              : Checkbox(value: checked, activeColor: accent, onChanged: (_) => choose())),
            Expanded(child: Text(title, style: TextStyle(color: text))),
          ]),
        )));
      },
    ));
    return ReaderTheme(config: c, child: Material(color: Color(c['background']), child: Column(children: [
      AppBar(primary: false, automaticallyImplyLeading: false, title: _single && _searching
        ? TextField(controller: _filter, autofocus: true, onChanged: (_) => _query(),
            style: TextStyle(color: Color(c['foreground'])), decoration: InputDecoration(
              hintText: label('filter'), hintStyle: TextStyle(color: Color(c['foreground']))))
        : Text(label('title')), actions: [
          if (_single) IconButton(tooltip: label('filter'),
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () {
              if (_filter.text.isNotEmpty) {
                _filter.clear();
                _query();
              } else {
                setState(() => _searching = !_searching);
              }
            }),
        ]),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 11), child: Row(children: [mode(false), mode(true)])),
      Expanded(child: RadioGroup<String>(groupValue: _source?['url'], onChanged: (url) {
        if (url != null) setState(() => _source = _sources.firstWhere((row) => row['url'] == url));
      }, child: list)),
      Row(children: [const SizedBox(width: 10), action('all'), const Spacer(), action('cancel'), action('ok')]),
    ])));
  }
}
