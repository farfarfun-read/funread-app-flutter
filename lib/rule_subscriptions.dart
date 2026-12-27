import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

const _channel = MethodChannel('funread/subscriptions');

class RuleSubscriptionsScreen extends StatefulWidget {
  const RuleSubscriptionsScreen({super.key});

  @override
  State<RuleSubscriptionsScreen> createState() => _RuleSubscriptionsState();
}

class _RuleSubscriptionsState extends State<RuleSubscriptionsScreen> {
  Map? _config;
  List<Map> _rows = [];
  int _request = 0;
  bool _moving = false;
  List<int>? _dragOrder;
  String? _error;

  String label(String key) => _config!['labels'][key];
  Color color(String key) => Color(_config![key]);
  List<String> get types => (_config!['types'] as List).cast<String>();

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final config = _config ?? await _channel.invokeMapMethod('config');
      final store = await _channel.invokeMethod<int>('store');
      final rows = await compute(storedRows, (store!, 'ruleSubs'));
      if (!mounted || request != _request) return;
      setState(() {
        _config = config;
        _rows = rows.toList();
        _error = null;
      });
    } on FormatException catch (error) {
      if (mounted && request == _request) setState(() => _error = error.message);
    } on PlatformException catch (error) {
      if (mounted && request == _request) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _send(String method, Map data) async {
    try {
      await _channel.invokeMethod<void>(method, data);
      if (method == 'move' && mounted) await _load();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _edit(BuildContext context, [Map? row]) async {
    int type = row?['type'] ?? 0;
    if (type < 0 || type >= types.length) type = 0;
    String name = row?['name'] ?? '';
    String url = row?['url'] ?? '';
    var saving = false;
    String? failure;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        backgroundColor: color('background'),
        title: Text(label('title')),
        contentPadding: const EdgeInsets.all(16),
        content: SingleChildScrollView(child: AbsorbPointer(absorbing: saving,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Padding(padding: const EdgeInsets.all(3), child: Text(label('type'), style: TextStyle(color: color('accent')))),
            Flexible(child: DropdownButton<int>(
              value: type,
              items: [for (var i = 0; i < types.length; i++) DropdownMenuItem(value: i, child: Text(types[i]))],
              onChanged: (value) => update(() => type = value!),
            )),
          ]),
          TextFormField(initialValue: name, maxLines: null, onChanged: (value) => name = value,
            decoration: InputDecoration(labelText: label('name'))),
          TextFormField(initialValue: url, maxLines: null, onChanged: (value) => url = value,
            decoration: const InputDecoration(labelText: 'Url')),
          if (failure != null) Semantics(liveRegion: true, child: Text(failure!,
            style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]))),
        actions: [
          TextButton(onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(label('cancel'), style: TextStyle(color: color('accent')))),
          TextButton(onPressed: saving ? null : () async {
            if (saving) return;
            update(() {
              saving = true;
              failure = null;
            });
            try {
              await _channel.invokeMethod<void>('save', {
                'id': row?['id'], 'before': ?row, 'name': name, 'url': url, 'type': type,
              });
              if (context.mounted) Navigator.pop(context);
            } on PlatformException catch (e) {
              if (context.mounted) {
                update(() {
                  saving = false;
                  failure = e.message ?? e.code;
                });
              }
            }
          }, child: Text(label('ok'), style: TextStyle(color: color('accent')))),
        ],
      )),
    );
  }

  void _move(int from, int to) {
    if (_moving || from == to || from < 0 || to < 0 || from >= _rows.length || to >= _rows.length) return;
    final order = [for (final row in _rows) row['id'] as int];
    final original = _dragOrder;
    _dragOrder = null;
    if (original != null && !listEquals(original, order)) return;
    final data = {
      'id': order[from], 'target': order[to], 'order': order,
    };
    _moving = true;
    setState(() => _rows.insert(to, _rows.removeAt(from)));
    _send('move', data).whenComplete(() { _moving = false; });
  }

  Widget _row(BuildContext context, int index) {
    final row = _rows[index];
    final type = row['type'] as int;
    final accent = color('accent');
    return ReorderableDelayedDragStartListener(
      key: ValueKey(row['id']), index: index,
      child: InkWell(
        onTap: () => _send('open', {'id': row['id'], 'before': row}),
        child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.all(3),
              child: Text(row['name'], style: TextStyle(fontSize: 16, height: 1.5, color: color('text')))),
            Row(children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                child: Text(types[type >= 0 && type < types.length ? type : 0],
                  style: TextStyle(fontSize: 12, height: 17 / 12,
                    color: accent.computeLuminance() > .22 ? Colors.black : Colors.white)),
              ),
              Expanded(child: Padding(padding: const EdgeInsets.all(3), child: _url(row['url']))),
            ]),
          ])),
          SizedBox.square(dimension: 36, child: IconButton(
            tooltip: label('edit'), padding: EdgeInsets.zero, icon: ImageIcon(MemoryImage(_config!['edit']), color: color('text')),
            onPressed: () => _edit(context, row),
          )),
          SizedBox.square(dimension: 36, child: PopupMenuButton<String>(
            tooltip: label('more'), padding: EdgeInsets.zero, icon: ImageIcon(MemoryImage(_config!['more']), color: color('text')),
            itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text(label('delete')))],
            onSelected: (method) => _send(method, {'id': row['id'], 'before': row}),
          )),
        ])),
      ),
    );
  }

  Widget _url(String url) => LayoutBuilder(builder: (context, constraints) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 12, height: 17 / 12, letterSpacing: .4, color: color('secondary'));
    final painter = TextPainter(textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context));
    bool fits(String value) {
      painter.text = TextSpan(text: value, style: style);
      painter.layout();
      return painter.width <= constraints.maxWidth;
    }
    var display = url.replaceAll('\n', ' ');
    if (!fits(display)) {
      final chars = display.characters.toList();
      var lo = 0, hi = chars.length;
      String crop(int n) => '${chars.take((n + 1) ~/ 2).join()}…${chars.skip(chars.length - n ~/ 2).join()}';
      while (hi - lo > 1) {
        final mid = (lo + hi) ~/ 2;
        if (fits(crop(mid))) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      display = crop(lo);
    }
    painter.dispose();
    return Text(display, semanticsLabel: url, maxLines: 1, style: style);
  });

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(body: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    }
    if (_config == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ReaderTheme(config: _config!, child: Builder(builder: (context) => Scaffold(
      backgroundColor: color('background'),
      appBar: AppBar(
        leading: const BackButton(onPressed: SystemNavigator.pop),
        title: Text(label('title')),
        actions: [IconButton(tooltip: label('add'), icon: ImageIcon(MemoryImage(_config!['add'])), onPressed: () => _edit(context))],
      ),
      body: _rows.isEmpty
        ? Center(child: Padding(padding: const EdgeInsets.all(16),
            child: Text(label('empty'), textAlign: TextAlign.center, style: TextStyle(color: color('secondary')))))
        : ReorderableListView.builder(
            buildDefaultDragHandles: false, itemCount: _rows.length, onReorderItem: _move,
            onReorderStart: (_) => _dragOrder = [for (final row in _rows) row['id'] as int],
            itemBuilder: _row, padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          ),
    )));
  }
}
