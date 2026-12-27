import 'package:flutter/material.dart';

import 'reader_theme.dart';

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.config,
    required this.load,
    required this.open,
    required this.remove,
    required this.onSort,
    required this.enable,
  });
  final Map config;
  final Future<Map> Function(int, String) load;
  final Future<void> Function(String) open;
  final Future<void> Function(String?) remove;
  final Future<void> Function(int) onSort;
  final Future<void> Function(bool) enable;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  final _search = TextEditingController();
  late final Map _config = {...widget.config};
  Map? _page;
  int _request = 0;
  bool _failed = false;

  String _label(String id) => _config['labels'][id] as String;
  Color _color(String id) => Color(_config[id] as int);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final page = await widget.load(_config['sort'], _search.text);
      if (!mounted || request != _request) return;
      setState(() {
        _failed = false;
        _page = page;
      });
    } on Exception {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  Future<void> _action(Future<void> Function() change) async {
    try {
      await change();
      if (mounted) await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _confirm(String? name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label('delete')),
        content: Text(
          name == null ? _label('confirm') : _label('confirmName').replaceFirst(RegExp(r'%(1\$)?s'), name),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(_label('yes'))),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _action(() => widget.remove(name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final retry = Center(
      child: IconButton(onPressed: _load, tooltip: _label('retry'), icon: const Icon(Icons.refresh)),
    );
    final rows = _page?['rows'] as List? ?? [];
    final background = _color('background');
    final primary = _color('primary');
    final titleColor = readerBrightness(primary) == Brightness.dark ? Colors.white : Colors.black87;
    return ReaderTheme(
      config: _config,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: primary,
          foregroundColor: titleColor,
          leading: const BackButton(),
          titleSpacing: 0,
          title: Container(
            margin: const EdgeInsetsDirectional.only(start: 16),
            height: 30,
            child: TextField(
              controller: _search,
              style: TextStyle(fontSize: 14, color: titleColor),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0x10000000),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(35), borderSide: BorderSide.none),
                hintText: _label('search'),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                prefixIcon: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16),
                  child: Icon(Icons.search, size: 16, color: titleColor.withValues(alpha: .65)),
                ),
                hintStyle: TextStyle(color: titleColor.withValues(alpha: .65)),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.close, size: 18, color: titleColor),
                        tooltip: _label('clear'),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                          _load();
                        },
                      ),
              ),
              onChanged: (_) {
                setState(() {});
                _load();
              },
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
            ),
          ),
          actions: [
            PopupMenuButton<int>(
              icon: const Icon(Icons.sort),
              tooltip: _label('sort'),
              onSelected: (sort) => _action(() async {
                await widget.onSort(sort);
                _config['sort'] = sort;
              }),
              itemBuilder: (_) => [
                for (final (i, key) in ['byName', 'byTime', 'byDate'].indexed)
                  CheckedPopupMenuItem(value: i, checked: _config['sort'] == i, child: Text(_label(key))),
              ],
            ),
            SizedBox(
              width: 40,
              child: PopupMenuButton<bool>(
                onSelected: (enabled) => _action(() async {
                  await widget.enable(enabled);
                  _config['enabled'] = enabled;
                }),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: !_config['enabled'],
                    checked: _config['enabled'],
                    child: Text(_label('enable')),
                  ),
                ],
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _failed
              ? retry
              : _page == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    _row(null, _page!['total'], null),
                    Expanded(
                      child: ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) => _row(rows[i]['name'], rows[i]['time'], rows[i]['date']),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _row(String? name, String time, String? date) {
    Widget text(String value, {bool secondary = false}) => Padding(
      padding: const EdgeInsets.all(6),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: _color(secondary ? 'secondary' : 'text'), fontSize: 14, height: 1.5),
      ),
    );
    Widget line(String label, String value) => Row(
      children: [
        text(_label(label), secondary: true),
        Expanded(child: text(value, secondary: true)),
      ],
    );
    return InkWell(
      onTap: name == null ? null : () => _action(() => widget.open(name)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text(name ?? _label('total')),
                  if (name == null) text(time, secondary: true) else line('time', time),
                  if (date != null) line('date', date),
                ],
              ),
            ),
            InkWell(
              onTap: () => _confirm(name),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Center(child: text(_label('clear'))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
