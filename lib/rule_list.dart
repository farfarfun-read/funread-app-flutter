import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'notice.dart';
import 'reader_theme.dart';
import 'rule_edit.dart';
import 'selection_bar.dart';

const _channel = MethodChannel('funread/rules');

class RuleListScreen extends StatefulWidget {
  const RuleListScreen({super.key});

  @override
  State<RuleListScreen> createState() => _RuleListState();
}

class _RuleListState extends State<RuleListScreen> {
  final _search = TextEditingController();
  Set<int> _checked = {};
  String? _hint;
  Map<String, String> _shelfGroups = {};
  List<String> _groups = [];
  final _scroll = ScrollController();
  final _tiles = <String, GlobalKey>{};
  String? _checkMessage;
  Map? _config;
  Map? _selection;
  int _revision = 0;
  bool _reloading = false;
  bool _dirty = false;
  bool get _replacements => _config?['stored'] == 'replace_rules';
  final _keptRules = <String, Map>{};
  String _query = '';
  String? _chosen;
  final _viewport = GlobalKey();
  late Map _snapshot;
  List<Map> _rows = [];
  List<Map>? _dragRows;
  String? _error;
  Timer? _edge;
  int _first = 0;
  int _last = 0;
  bool _checking = false;
  List<bool> _groupButtons = const [true, true];

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (_replacements && _search.text != _query) {
        _query = _search.text;
        _reload();
      }
    });
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'checking') setState(() => _checkMessage = call.arguments);
      if (call.method == 'hint') setState(() => _hint = call.arguments);
      if (call.method == 'shelfGroups') setState(() => _shelfGroups = Map<String, String>.from(call.arguments));
      if (call.method == 'checked') setState(() => _checked = Set<int>.from(call.arguments));
      if (call.method == 'groups') setState(() => _groups = List<String>.from(call.arguments));
      if (call.method == 'filter') _setQuery(call.arguments);
      if (call.method == 'groupButtons') setState(() => _groupButtons = List<bool>.from(call.arguments));
      if (call.method == 'reload') await _reload();
      if (call.method == 'rows') _display(call.arguments);
      if (call.method == 'interval' && _selection != null && call.arguments == _snapshot['revision']) {
        final first = _rows.indexWhere((row) => row['selected']);
        if (first < 0) return;
        final last = _rows.lastIndexWhere((row) => row['selected']);
        _select(_rows.getRange(first, last + 1), true);
      }
      if (call.method == 'messages') {
        final messages = call.arguments as Map;
        setState(() {
          for (final row in _rows) {
            if (messages.containsKey(row['id'])) row['status'] = messages[row['id']];
          }
        });
      }
    });
    // Send the populated list as the first frame of the embedded surface.
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  void _display(Map snapshot) {
    if (!mounted) return;
    final rows = List<Map>.from(snapshot['rows']);
    final first = snapshot['firstSelectionRevision'] as int?;
    if (first != null && _config?['books'] == true && _rows.isNotEmpty &&
        _snapshot['revision'] >= first && _rows.length == rows.length) {
      final checked = {for (final row in _rows) row['id']: row['selected']};
      for (final row in rows) {
        row['selected'] = checked[row['id']] ?? row['selected'];
      }
    }
    _snapshot = snapshot;
    _edge?.cancel();
    _first = _last = -1;
    final ids = rows.map((row) => row['id']).toSet();
    _tiles.removeWhere((id, _) => !ids.contains(id));
    setState(() {
      _rows = rows;
      if (_config?['stored'] == null) {
        for (final (slot, row) in rows.indexed) {
          row['slot'] = slot;
        }
        if (_config?['menu'] != null) _selectionChanged();
      }
    });
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      // Do not publish row semantics while the first frame is still waiting on icons.
      await Future.wait([
        for (final key in ['edit', 'delete', 'groupIcon', 'sortIcon'])
          if (config[key] != null) precacheImage(MemoryImage(config[key]), context),
      ]);
      if (!mounted) return;
      if (config['stored'] != null) {
        _config = config;
        await _reload();
      } else {
        final rows = await _channel.invokeMethod<Map>('ready');
        if (!mounted) return;
        _config = config;
        _error = null;
        _display(rows!);
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _edge?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _dirty = true;
    if (_reloading) return;
    _reloading = true;
    try {
      while (mounted && _dirty) {
        _dirty = false;
        final config = _config!;
        final store = await _channel.invokeMethod<int>('store');
        final picker = config['picker'] == true;
        final List<Map> rows;
        if (_replacements) {
          final table = _query == config['labels']['noGroup'] ? 'ungrouped' : 'replace_rules';
          final result = await compute(homeSources, (store!, table, _query));
          if (!mounted || _dirty) continue;
          _groups = List<String>.from(result['groups']);
          rows = [for (final base in result['items']) _replacementRow(base)];
          if (_query.isEmpty) {
            final ids = rows.map((row) => row['id']).toSet();
            _keptRules.removeWhere((id, _) => !ids.contains(id));
          }
        } else {
          rows = await compute(storedRows, (store!, config['stored'] as String));
          if (!mounted || _dirty) continue;
          final selected = {for (final row in _rows) if (row['selected']) row['id']};
          if (picker && _chosen == null && config['hasRegex'] == true) {
            _chosen = rows.where((row) => row['rule'] == config['regex']).lastOrNull?['id'];
          }
          for (final row in rows) {
            row['selected'] = picker ? row['id'] == _chosen : selected.contains(row['id']);
          }
        }
        _error = null;
        _display({'rows': rows, 'revision': ++_revision, 'direction': 0, 'books': false,
          'filtered': _replacements, 'picker': picker});
        _selectionChanged();
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      _reloading = false;
    }
  }

  Map _replacementRow(Map base) {
    final id = base['id'].toString();
    final group = base['group'] as String?;
    final selected = _keptRules[id];
    final matches = selected != null && const [
      'name', 'pattern', 'replacement', 'scope', 'excludeScope', 'scopeTitle',
      'scopeContent', 'isRegex', 'timeoutMillisecond',
    ].every((key) => (selected[key] ?? '') == (base[key] ?? ''));
    return {
      'id': id, 'order': base['order'], 'base': base, 'selected': matches,
      'enabled': base['isEnabled'], 'manual': true, 'compact': true,
      'name': group == null || group.trim().isEmpty ? base['name'] : "${base['name']} ($group)",
    };
  }

  void _selectionChanged() {
    final config = _config!;
    final selected = _rows.where((row) => row['selected'] == true);
    if (config['picker'] == true) {
      _send('chosen', {'name': selected.firstOrNull?['name']});
      return;
    }
    if (_replacements) {
      for (final row in _rows) {
        if (row['selected']) {
          _keptRules[row['id']] = row['base'];
        } else {
          _keptRules.remove(row['id']);
        }
      }
    }
    final count = selected.length;
    final all = count > 0 && count == _rows.length;
    final format = config['labels'][all ? 'clearAll' : 'all'] as String;
    _selection = {
      'revision': ++_revision, 'all': all, 'enabled': count > 0,
      'count': format.replaceAll(r'%1$d', '$count').replaceAll(r'%2$d', '${_rows.length}'),
    };
  }

  void _batch(int revision, {String? action, int? item}) {
    if (_selection?['revision'] != revision) return;
    if (action == 'all' || action == 'inverse') {
      _select(_rows, action == 'all' ? !_selection!['all'] : null,
        clear: action == 'all' && _selection!['all'] && _config!['books'] == true);
      return;
    }
    if (_config!['stored'] == null) {
      _send('batch', {'revision': _snapshot['revision'], 'action': ?action, 'item': ?item});
      return;
    }
    final rows = _rows.where((row) => row['selected'] == true).toList();
    if (rows.isEmpty) return;
    if (_replacements) {
      final bases = [for (final row in rows) row['base']];
      if (item == 2) {
        _send('export', {'rows': bases});
      } else {
        _send('change', {'change': {
          'action': switch (item) {3 => 'top', 4 => 'bottom', null => 'delete', _ => 'enable'},
          'rows': bases, 'batch': true, if (item == 0 || item == 1) 'enabled': item == 0,
        }});
      }
      return;
    }
    if (item == 2) {
      _send('export', {'data': exportRules(rows, _config!['toc'])});
      return;
    }
    _send('change', {
      'change': {
        'action': action == 'main' ? 'delete' : 'enable',
        'ids': [for (final row in rows) row['id']],
        if (item != null) 'enabled': item == 0,
      },
    });
  }

  Future<void> _send(String method, Map data) async {
    try {
      if (_replacements) {
        if (method == 'move') {
          final orders = data['orders'] as Map;
          data = {'change': {
            'action': 'move', 'renumber': data['renumber'],
            'rows': [for (final row in _rows) if (orders.containsKey(row['id']))
              [row['base']['id'], row['order'], orders[row['id']]]],
          }};
          method = 'change';
        } else if (const {'top', 'bottom', 'enable', 'delete'}.contains(method)) {
          final row = _rows.where((row) => row['id'] == data['id']).firstOrNull;
          if (row == null) return;
          data = {
            if (method == 'delete') 'name': row['base']['name'],
            'change': {'action': method, 'rows': [row['base']], if (method == 'enable') 'enabled': data['enabled']},
          };
          method = 'change';
        }
      } else if (_config?['stored'] != null) {
        if (method == 'choose') {
          _chosen = data['id'];
          setState(() {
            for (final row in _rows) {
              row['selected'] = row['id'] == _chosen;
            }
            _selectionChanged();
          });
          return;
        }
        if (method == 'acceptRule') {
          final row = _rows.where((row) => row['id'] == _chosen).firstOrNull;
          if (row == null) return;
          data = {'rule': row['rule']};
        } else if (method == 'move') {
          data = {'change': {'action': 'move', 'orders': data['orders']}};
          method = 'change';
        } else if (const {'top', 'bottom', 'enable', 'delete'}.contains(method)) {
          final row = _rows.where((row) => row['id'] == data['id']).firstOrNull;
          if (row == null) return;
          data = {
            if (method == 'delete') 'name': row['name'],
            'change': {
              'action': method,
              if (method == 'top' || method == 'bottom') 'id': int.parse(row['id']) else 'ids': [row['id']],
              if (method == 'enable') 'enabled': data['enabled'],
            },
          };
          method = 'change';
        }
      }
      await _channel.invokeMethod<void>(method, data);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _move(int from, int to) {
    final before = _dragRows;
    _dragRows = null;
    if (before != null && !identical(before, _rows)) return;
    if (from == to || from < 0 || to < 0 || from >= _rows.length || to >= _rows.length ||
        _snapshot['direction'] == null || _rows[from]['drag'] == false) {
      return;
    }
    final move = ruleMove(_snapshot, _rows, from, to);
    _send('move', move);
    // The source managers can reject a stale reorder. Wait for their persisted order.
    if (!_rows[from].containsKey('manual')) {
      final orders = move['orders'] as Map;
      for (final row in _rows) {
        row['order'] = orders[row['id']] ?? row['order'];
      }
      setState(() => _rows.insert(to, _rows.removeAt(from)));
    }
  }

  void _select(Iterable<Map> rows, bool? checked, {bool clear = false}) {
    final added = <int>[], removed = <int>[];
    setState(() {
      for (final row in rows) {
        final next = checked ?? !row['selected'];
        if (row['selected'] == next) continue;
        row['selected'] = next;
        if (row['slot'] != null) (next ? added : removed).add(row['slot']);
      }
      if (_config!['menu'] != null) _selectionChanged();
    });
    if (_config!['stored'] == null) {
      _send('select', {
        'revision': _snapshot['revision'], if (clear) 'clear': true,
        'checked': Int32List.fromList(added), 'unchecked': Int32List.fromList(removed),
      });
    }
  }

  // ToggleAndReverse restores the first row's old value when sliding back.
  void _extend(double y) {
    if (_first < 0 || _first >= _rows.length || _last >= _rows.length) return;
    for (var i = 0; i < _rows.length; i++) {
      final box = _tiles[_rows[i]['id']]?.currentContext?.findRenderObject() as RenderBox?;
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
    if (_first < 0) return;
    final box = _viewport.currentContext!.findRenderObject() as RenderBox;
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

  Widget _book(Map row, VoidCallback toggle) {
    final config = _config!;
    final secondary = Color(config['secondary']);
    final labels = config['labels'] as Map;
    final small = TextStyle(fontSize: 12, color: secondary);
    void send(String method) => _send(method, {'id': row['id']});
    Widget action(String key) => Semantics(button: true, child: InkWell(
      onTap: () => send(key),
      child: Padding(padding: const EdgeInsets.all(10),
        child: Text(labels[key], style: TextStyle(color: secondary))),
    ));
    return Column(children: [
      InkWell(onTap: toggle, child: Padding(padding: const EdgeInsets.all(6), child: Row(children: [
        SizedBox(width: 52, child: Checkbox(value: row['selected'], activeColor: Color(config['accent']),
          semanticLabel: row['name'], onChanged: (_) => toggle())),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Flexible(child: InkWell(onTap: row['openTitle'] == true ? () => send('open') : null,
              child: Padding(padding: const EdgeInsets.all(3), child: Text(row['name'],
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: Color(config['text'])))))),
            if (row['author'] != '') Flexible(child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Text(row['author'], maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
            )),
          ]),
          Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(3, 8, 3, 0),
              child: Text("${row['origin']}  ${row['groups'] == '' ? labels['noGroup'] : row['groups']}",
                maxLines: 1, overflow: TextOverflow.ellipsis, style: small))),
            action('assign'), action('delete'),
          ]),
        ])),
      ]))),
      const ReaderDivider(),
    ]);
  }

  Widget _group(Map row, bool select) {
    final config = _config!;
    final checked = row['enabled'] as bool;
    final accent = Color(config['accent']);
    final style = TextStyle(color: Color(config[select ? 'text' : 'secondary']),
      fontSize: 14, height: 20 / 14, letterSpacing: 0);
    void change(bool? value) => _send('enable', {'id': row['id'], 'enabled': value});
    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        if (select) Expanded(child: MergeSemantics(child: InkWell(
          onTap: () => change(!checked),
          child: Row(children: [
            SizedBox(width: 32, height: 36, child: Checkbox(
              activeColor: accent, value: checked, onChanged: change)),
            Expanded(child: Text(row['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
          ]),
        ))) else Expanded(child: Text(row['name'], style: style)),
        InkWell(onTap: () => _send('edit', {'id': row['id']}), child: Padding(
          padding: const EdgeInsets.all(8), child: Text(config['labels']['edit'], style: style),
        )),
        if (!select) Semantics(label: row['name'], child: SizedBox.square(
          dimension: 48, child: Switch(value: checked, activeThumbColor: accent, onChanged: change),
        )),
      ])),
      const ReaderDivider(),
    ]);
  }

  Widget _row(BuildContext context, int index) {
    final row = _rows[index];
    final id = row['id'] as String;
    final toc = _config!['toc'] == true;
    final picker = _config!['picker'] == true;
    final source = row.containsKey('manual');
    final status = row['status'] as List?;
    final explore = row['explore'] as bool?;
    final checked = row['selected'] as bool;
    final text = Color(_config!['text']);
    final accent = Color(_config!['accent']);
    final labels = _config!['labels'] as Map;
    void toggle() {
      if (picker) {
        if (!checked) _send('choose', {'id': id});
      } else {
        _select([row], !checked);
      }
    }
    return ReorderableDelayedDragStartListener(
      key: ValueKey(id), index: index, enabled: row['drag'] != false,
      child: Stack(key: _tiles.putIfAbsent(id, GlobalKey.new), children: [
        if (_config!.containsKey('groupSelect')) _group(row, _config!['groupSelect'])
        else if (_config!['books'] == true) _book(row, toggle)
        else Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (row['host'] != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(row['host'], maxLines: 1, style: TextStyle(color: accent, fontSize: 16, height: 1.375))),
          Padding(padding: row['compact'] == true ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
              : toc || source ? EdgeInsets.fromLTRB(16, 16, 16, source && status == null ? 16 : 0)
              : const EdgeInsets.all(8),
            child: Row(children: [
            Expanded(child: MergeSemantics(child: InkWell(onTap: toggle, child: Row(children: [
              SizedBox(width: 32, height: 36, child: picker
                ? RadioGroup<String>(groupValue: checked ? id : null, onChanged: (_) => toggle(),
                    child: Radio<String>(value: id, activeColor: accent))
                : Checkbox(activeColor: accent, value: checked, onChanged: (_) => toggle())),
              Expanded(child: Text(row['name'], style: TextStyle(color: text),
                maxLines: toc || source ? 1 : null, overflow: toc || source ? TextOverflow.ellipsis : null)),
            ])))),
            Padding(padding: EdgeInsets.symmetric(horizontal: picker ? 0 : 6), child: Semantics(
              label: labels['enable'],
              child: SizedBox(width: 46, height: 36, child: Switch(value: row['enabled'], activeThumbColor: accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (value) => _send('enable', {'id': id, 'enabled': value}))),
            )),
            for (final key in ['edit', if ((!toc && !source) || picker) 'delete']) SizedBox.square(dimension: 36, child: IconButton(
              tooltip: labels[key], padding: const EdgeInsets.all(6), color: text,
              icon: ImageIcon(MemoryImage(_config![key])),
              onPressed: () => _send(key, {'id': id}),
            )),
            if ((toc || source) && !picker) SizedBox.square(dimension: 36, child: Stack(children: [
              PopupMenuButton<(String, Map)>(
                tooltip: labels['more'], padding: EdgeInsets.zero,
                icon: Icon(Icons.more_vert, color: text),
                onSelected: (choice) {
                  final (action, opened) = choice;
                  if (source && !_rows.contains(opened)) return;
                  _send(action, {'id': opened['id']});
                },
                itemBuilder: (_) => [
                  for (final action in [
                    if (row['manual'] != false) ...['top', 'bottom'],
                    if (row['login'] == true) 'login',
                    if (row.containsKey('login')) ...['search', 'debug'],
                    'delete',
                    if (explore != null) explore ? 'disableExplore' : 'enableExplore',
                  ]) PopupMenuItem(value: (action, row), child: Text(labels[action])),
                ],
              ),
              if (explore != null) Positioned(right: 0, top: 0, child: IgnorePointer(child: Semantics(
                label: labels[explore ? 'exploreOn' : 'exploreOff'],
                child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
                  color: Color(explore ? 0xff00ff00 : 0xffff0000)), child: const SizedBox.square(dimension: 8)),
              ))),
            ])),
          ])),
          if (status != null) Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: Row(children: [
              Expanded(child: Text(status.first, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Color(_config!['secondary'])))),
              if (status.last == true) SizedBox.square(dimension: 25,
                child: CircularProgressIndicator(color: accent, strokeWidth: 2)),
            ])),
          if (toc) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(row['example'] ?? '', style: TextStyle(
              color: Color(_config!['secondary']), fontSize: 12, height: 1.5,
            ))),
          const ReaderDivider(),
        ]),
        if (!picker) PositionedDirectional(start: 16, width: 34, top: 0, bottom: 0, child: GestureDetector(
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

  void _setQuery(String value) {
    setState(() => _search.value = TextEditingValue(
      text: value, selection: TextSelection.collapsed(offset: value.length)));
    FocusScope.of(context).unfocus();
  }

  Widget _searchHeader(Map config) {
    void filter(String value) {
      if (!_replacements) _send('filter', {'query': value});
    }
    void apply(String value) {
      _setQuery(value);
      filter(value);
    }
    void action(int item) {
      if (_replacements && item == 7) {
        apply(config['labels']['noGroup']);
      } else {
        _send('ruleAction', {'item': item});
      }
    }
    return AppBar(
      automaticallyImplyLeading: false, titleSpacing: 0,
      leading: BackButton(onPressed: () => _send('back', {})),
      title: ReaderSearchField(config: config, controller: _search, hint: _hint,
        onChanged: filter),
      actions: [
        if (config['sortActions'] != null) PopupMenuButton<int>(
          tooltip: config['sortLabel'], icon: ImageIcon(MemoryImage(config['sortIcon'])),
          onSelected: action,
          itemBuilder: (_) => [for (final item in Map<int, String>.from(config['sortActions']).entries)
            CheckedPopupMenuItem(value: item.key, checked: _checked.contains(item.key), child: Text(item.value))],
        ),
        if (config['groupActions'] != null) PopupMenuButton<Object>(
          tooltip: config['groupLabel'], icon: ImageIcon(MemoryImage(config['groupIcon'])),
          onSelected: (value) {
            if (value is int) action(value);
            if (value is String) {
              if (config['books'] == true) {
                _send('shelfGroup', {'id': value});
              } else if (_groups.contains(value)) {
                apply('group:$value');
              }
            }
          },
          itemBuilder: (_) => [
            for (final item in Map<int, String>.from(config['groupActions']).entries)
              PopupMenuItem<Object>(value: item.key, child: Text(item.value)),
            for (final group in _shelfGroups.entries)
              PopupMenuItem<Object>(value: group.key, child: Text(group.value)),
            for (final name in _groups) PopupMenuItem<Object>(value: name, child: Text(name)),
          ],
        ),
        PopupMenuButton<int>(
          tooltip: config['overflow'], onSelected: action,
          itemBuilder: (_) => [for (final item in Map<int, String>.from(config['ruleActions']).entries)
            if (config['checkable']?.contains(item.key) == true)
              CheckedPopupMenuItem(value: item.key, checked: _checked.contains(item.key), child: Text(item.value))
            else PopupMenuItem(value: item.key, child: Text(item.value))],
        ),
      ],
    );
  }

  Widget _ruleHeader(Map config) {
    if (config['hint'] != null) return _searchHeader(config);
    final picker = config['picker'] == true;
    final items = Map<int, String>.from(config['ruleActions']);
    final add = config['addRule'] as int;
    void action(int item) => _send('ruleAction', {'item': item});
    return AppBar(
      primary: !picker, automaticallyImplyLeading: false,
      leading: picker ? null : BackButton(onPressed: () => _send('back', {})),
      titleSpacing: picker ? 0 : null,
      title: Padding(
        padding: EdgeInsetsDirectional.only(start: picker ? 16 : 0),
        child: Text(config['ruleTitle'], maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      actions: [
        IconButton(tooltip: items.remove(add), icon: const Icon(Icons.add),
          onPressed: _groupButtons.first ? () => action(add) : null),
        if (items.isNotEmpty) PopupMenuButton<int>(
          tooltip: config['overflow'], onSelected: action,
          itemBuilder: (_) => [for (final item in items.entries)
            PopupMenuItem(value: item.key, child: Text(item.value))],
        ),
      ],
    );
  }

  Widget _ruleButtons(Map config) {
    Widget button(String label, String method, String color) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 16),
      child: InkWell(onTap: label == 'ok' && !_groupButtons.last ? null : () => _send(method, {}), child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(config['labels'][label], style: TextStyle(
          color: Color(config[color]), fontSize: 14, height: 19 / 14, letterSpacing: 0)),
      )),
    );
    return Align(alignment: AlignmentDirectional.centerEnd, child: Wrap(children: [
      if (config['groupSelect'] != false) button('cancel', 'cancelRule', 'secondary'),
      button('ok', 'acceptRule', 'accent'),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (_config == null) return const SizedBox.shrink();
    final bar = _selection;
    final config = _config!;
    final header = config['ruleTitle'] != null || config['hint'] != null;
    final list = Scrollbar(key: _viewport, controller: _scroll, interactive: true,
      child: ReorderableListView.builder(
        scrollController: _scroll, padding: EdgeInsets.zero, buildDefaultDragHandles: false,
        itemCount: _rows.length, itemBuilder: _row, onReorderItem: _move,
        onReorderStart: (_) => _dragRows = _rows,
      ));
    return ReaderTheme(config: config, child: Material(
      color: Color(_config!['background']),
      child: Stack(fit: StackFit.expand, children: [
        bar == null && !header ? list : Column(children: [
          if (header) SizedBox(
            height: kToolbarHeight + (config['picker'] == true ? 0 : MediaQuery.paddingOf(context).top),
            child: _ruleHeader(config),
          ),
          Expanded(child: list),
          if (config['picker'] == true && config['ruleTitle'] != null) _ruleButtons(config),
          if (bar != null) ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
            child: SingleChildScrollView(primary: false, child: SelectionBar(
              config: config, selection: bar, mainLabel: config['labels']['main'],
              menu: Map<int, String>.from(config['menu']),
              send: (action) => _batch(bar['revision'], action: action),
              onMenu: (item, opened) => _batch(opened, item: item),
            )),
          ),
        ]),
        if (_checkMessage != null) Positioned(bottom: 0, left: 0, right: 0, child: ReaderNotice(
          message: _checkMessage!, label: config['labels']['cancel'],
          accept: () => _channel.invokeMethod<void>('stopCheck'),
        )),
      ]),
    ));
  }
}
