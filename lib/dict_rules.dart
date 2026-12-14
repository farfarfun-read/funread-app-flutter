import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/dictRules');

class DictRulesScreen extends StatefulWidget {
  const DictRulesScreen({super.key});

  @override
  State<DictRulesScreen> createState() => _DictRulesState();
}

class _DictRulesState extends State<DictRulesScreen> {
  final _scroll = ScrollController();
  final _tiles = <String, GlobalKey>{};
  Map? _config;
  List<Map> _rows = [];
  String? _error;
  Timer? _edge;
  int _first = 0;
  int _last = 0;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') _display(List<Map>.from(call.arguments));
    });
    // Send the populated list as the first frame of the embedded surface.
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  void _display(List<Map> rows) {
    if (!mounted) return;
    final names = rows.map((row) => row['name']).toSet();
    _tiles.removeWhere((name, _) => !names.contains(name));
    setState(() => _rows = rows);
  }

  Future<void> _load() async {
    try {
      _config = await _channel.invokeMapMethod('config');
      final rows = await _channel.invokeListMethod<Map>('ready');
      _error = null;
      _display(rows!.toList());
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _edge?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String method, Map data) async {
    try {
      await _channel.invokeMethod<void>(method, data);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _move(int from, int to) {
    if (from == to) return;
    _send('move', {'name': _rows[from]['name'], 'target': _rows[to]['name']});
    setState(() => _rows.insert(to, _rows.removeAt(from)));
  }

  void _select(Iterable<Map> rows, bool checked) {
    _send('select', {'names': rows.map((row) => row['name']).toList(), 'checked': checked});
  }

  // ToggleAndReverse restores the first row's old value when sliding back.
  void _extend(double y) {
    if (_first >= _rows.length || _last >= _rows.length) return;
    for (var i = 0; i < _rows.length; i++) {
      final box = _tiles[_rows[i]['name']]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final dy = box.globalToLocal(Offset(0, y)).dy;
      if (dy < 0 || dy >= box.size.height) continue;
      if (_last == i) return;
      final added = <Map>[], removed = <Map>[];
      for (var j = _last; j != i; j += i > _last ? 1 : -1) {
        final next = j + (i > _last ? 1 : -1);
        if ((next - _first).abs() > (j - _first).abs()) {
          added.add(_rows[next]);
        } else {
          removed.add(_rows[j]);
        }
      }
      if (removed.isNotEmpty) _select(removed, !_checking);
      if (added.isNotEmpty) _select(added, _checking);
      _last = i;
      return;
    }
  }

  void _slide(DragUpdateDetails event) {
    _edge?.cancel();
    final box = context.findRenderObject() as RenderBox;
    final h = box.size.height;
    final y = box.globalToLocal(event.globalPosition).dy.clamp(0.0, h - 1).toDouble();
    final globalY = box.localToGlobal(Offset(0, y)).dy;
    _extend(globalY);
    final speed = (y - y.clamp(h * .2, h * .8)) / (h * .2) * 10;
    if (speed == 0) return;
    _edge = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!_scroll.hasClients) return timer.cancel();
      final target = (_scroll.offset + speed).clamp(0.0, _scroll.position.maxScrollExtent);
      if (target == _scroll.offset) return timer.cancel();
      _scroll.jumpTo(target.toDouble());
      _extend(globalY);
    });
  }

  Widget _row(BuildContext context, int index) {
    final row = _rows[index];
    final name = row['name'] as String;
    final checked = row['selected'] as bool;
    final text = Color(_config!['text']);
    final accent = Color(_config!['accent']);
    final labels = _config!['labels'] as Map;
    void toggle() => _select([row], !checked);
    return ReorderableDelayedDragStartListener(
      key: ValueKey(name), index: index,
      child: Stack(key: _tiles.putIfAbsent(name, GlobalKey.new), children: [
        Column(children: [
          Padding(padding: const EdgeInsets.all(8), child: Row(children: [
            Expanded(child: MergeSemantics(child: InkWell(onTap: toggle, child: Row(children: [
              SizedBox(width: 32, height: 36, child: Checkbox(
                activeColor: accent, value: checked, onChanged: (_) => toggle(),
              )),
              Expanded(child: Text(name, style: TextStyle(color: text))),
            ])))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Semantics(
              label: labels['enable'],
              child: SizedBox(width: 52, height: 36, child: Switch(value: row['enabled'], activeThumbColor: accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (value) => _send('enable', {'name': name, 'enabled': value}))),
            )),
            for (final key in ['edit', 'delete']) SizedBox.square(dimension: 36, child: IconButton(
              tooltip: labels[key], padding: const EdgeInsets.all(6), color: text,
              icon: ImageIcon(MemoryImage(_config![key])),
              onPressed: () => _send(key, {'name': name}),
            )),
          ])),
          const ReaderDivider(),
        ]),
        PositionedDirectional(start: 16, width: 34, top: 0, bottom: 0, child: GestureDetector(
          excludeFromSemantics: true, behavior: HitTestBehavior.opaque, onTap: toggle,
          onVerticalDragStart: (_) {
            _first = _last = index;
            _checking = !checked;
            toggle();
          },
          onVerticalDragUpdate: _slide,
          onVerticalDragEnd: (_) => _edge?.cancel(),
          onVerticalDragCancel: () => _edge?.cancel(),
        )),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (_config == null) return const SizedBox.shrink();
    return ReaderTheme(config: _config!, child: Material(
      color: Color(_config!['background']),
      child: Scrollbar(controller: _scroll, interactive: true, child: ReorderableListView.builder(
        scrollController: _scroll, padding: EdgeInsets.zero, buildDefaultDragHandles: false,
        itemCount: _rows.length, itemBuilder: _row, onReorderItem: _move,
      )),
    ));
  }
}
