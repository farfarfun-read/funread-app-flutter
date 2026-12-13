import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  static const _channel = MethodChannel('funread/records');
  final _search = TextEditingController();
  Map<dynamic, dynamic>? _config;
  Map<String, dynamic>? _page;
  int _request = 0;
  bool _failed = false;

  String _label(String id) => _config!['labels'][id] as String;
  Color _color(String id) => Color(_config![id] as int);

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
      _config ??= (await _channel.invokeMapMethod('config'))!;
      if (!mounted || request != _request) return;
      final data = await _channel.invokeMethod<String>('search', _search.text);
      if (!mounted || request != _request) return;
      final page = await compute(recordPage, data!);
      if (!mounted || request != _request) return;
      setState(() {
        _failed = false;
        _page = page;
      });
    } on Exception {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  Future<void> _action(String method, [Object? value]) async {
    try {
      await _channel.invokeMethod<void>(method, value);
      if (!mounted || method == 'open') return;
      if (method == 'enable') {
        setState(() => _config!['enabled'] = value);
        return;
      }
      if (method == 'sort') _config!['sort'] = value;
      await _load();
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
    }
  }

  Future<void> _confirm(String? name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label('delete')),
        content: Text(
          name == null
              ? _label('confirm')
              : _label('confirmName').replaceFirst(RegExp(r'%(1\$)?s'), name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_label('no')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_label('yes')),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _action(name == null ? 'clear' : 'delete', name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final retry = Center(
      child: IconButton(
        onPressed: _load,
        tooltip: _config == null
            ? MaterialLocalizations.of(context).refreshIndicatorSemanticLabel
            : _label('retry'),
        icon: const Icon(Icons.refresh),
      ),
    );
    if (_config == null) {
      return Scaffold(
        body: _failed
            ? retry
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final rows = _page?['rows'] as List? ?? [];
    final background = _color('background');
    final primary = _color('primary');
    final titleColor =
        ThemeData.estimateBrightnessForColor(primary) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Theme(
      data: ThemeData(
        brightness: ThemeData.estimateBrightnessForColor(background),
        useMaterial3: false,
      ),
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: primary,
          foregroundColor: titleColor,
          leading: const BackButton(onPressed: SystemNavigator.pop),
          titleSpacing: 16,
          toolbarHeight: kToolbarHeight,
          shadowColor: const Color(0x55000000),
          elevation: (_config!['elevation'] as num?)?.toDouble(),
          title: SizedBox(
            height: 30,
            child: TextField(
              controller: _search,
              style: TextStyle(fontSize: 14, color: titleColor),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0x10000000),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(35),
                  borderSide: BorderSide.none,
                ),
                hintText: _label('search'),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                prefixIcon: Icon(Icons.search, size: 16, color: titleColor.withValues(alpha: .65)),
                hintStyle: TextStyle(color: titleColor.withValues(alpha: .65)),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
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
              onSelected: (sort) => _action('sort', sort),
              itemBuilder: (_) => [
                for (final (i, key) in ['byName', 'byTime', 'byDate'].indexed)
                  CheckedPopupMenuItem(
                    value: i,
                    checked: _config!['sort'] == i,
                    child: Text(_label(key)),
                  ),
              ],
            ),
            PopupMenuButton<bool>(
              onSelected: (enabled) => _action('enable', enabled),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: !_config!['enabled'],
                  checked: _config!['enabled'],
                  child: Text(_label('enable')),
                ),
              ],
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
                        itemBuilder: (context, i) => _row(
                          rows[i]['name'],
                          rows[i]['time'],
                          rows[i]['date'],
                        ),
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
        style: TextStyle(
          color: _color(secondary ? 'secondary' : 'text'),
          fontSize: 14, height: 1.45,
        ),
      ),
    );
    Widget line(String label, String value) => Row(
      children: [
        text(_label(label), secondary: true),
        Expanded(child: text(value, secondary: true)),
      ],
    );
    return InkWell(
      onTap: name == null ? null : () => _action('open', name),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text(name ?? _label('total')),
                  if (name == null)
                    text(time, secondary: true)
                  else
                    line('time', time),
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
