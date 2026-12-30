import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'reader_theme.dart';
import 'source_reader.dart' show cancellableSourceRequest;

Future<({String data, String expected})> readRuleSubscription(
  Map row, Future<List<Map>> Function() load, Future<String> Function(String) fetch,
) async {
  const types = ['bookSource', 'rssSource', 'replaceRule'];
  final selected = Map.of(row);
  final type = selected['type'];
  if (type is! int || type < 0 || type >= types.length) throw const FormatException('不支持的订阅类型');
  Future<void> check() async {
    final current = await load();
    if (!current.any((item) => ['id', 'name', 'url', 'type'].every((key) => item[key] == selected[key]))) {
      throw const FormatException('规则订阅已变更，请重新选择');
    }
  }

  await check();
  final data = await fetch(selected['url']);
  await check();
  return (data: data, expected: types[type]);
}

class RuleSubscriptionsScreen extends StatefulWidget {
  const RuleSubscriptionsScreen({
    super.key,
    required this.colors,
    required this.load,
    required this.open,
    required this.save,
    required this.delete,
    required this.move,
    required this.changes,
  });
  final Map colors;
  final Future<List<Map>> Function() load;
  final Stream<Set<String>> changes;
  final Future<void> Function(Map row) open, delete;
  final Future<void> Function(Map? row, String name, String url, int type) save;
  final Future<void> Function(List<int> order, int id, int target) move;

  @override
  State<RuleSubscriptionsScreen> createState() => _RuleSubscriptionsState();
}

class _RuleSubscriptionsState extends State<RuleSubscriptionsScreen> {
  late final StreamSubscription<Set<String>> _updates;
  bool _loading = true;
  static const _labels = {
    'title': '规则订阅',
    'name': '名称',
    'type': '类型',
    'cancel': '取消',
    'ok': '确定',
    'empty': '点击右上角添加规则订阅',
    'edit': '编辑',
    'more': '更多',
    'delete': '删除',
    'add': '添加',
  };
  List<Map> _rows = [];
  int _request = 0;
  int? _opening;
  VoidCallback? _cancelOpen;
  bool _moving = false;
  List<int>? _dragOrder;
  String? _error;

  String label(String key) => context.label(switch (key) {
    'title' => 'rule_subscription',
    'type' => 'book_type',
    'more' => 'more_menu',
    'empty' => 'rule_sub_empty_msg',
    _ => key,
  }, _labels[key]!);
  Color color(String key) => Color(widget.colors[key]);
  List<String> get types => [
    context.label('book_source', '书源'),
    context.label('rss_source', '订阅源'),
    context.label('replace_rule', '替换规则'),
  ];

  @override
  void initState() {
    super.initState();
    _updates = widget.changes.listen((tables) {
      if (tables.contains('ruleSubs')) _load();
    });
    _load();
  }

  @override
  void dispose() {
    _updates.cancel();
    _cancelOpen?.call();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final rows = await widget.load();
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _rows = rows.toList();
        _error = null;
      });
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = '$error');
    }
  }

  Future<void> _send(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) await _load();
    }
  }

  Future<void> _open(Map row) async {
    if (_opening != null) return;
    setState(() => _opening = row['id']);
    try {
      await _send(() => cancellableSourceRequest(() => widget.open(row), (cancel) {
        if (!mounted || _opening != row['id']) return cancel();
        _cancelOpen = cancel;
      }));
    } finally {
      _cancelOpen = null;
      if (mounted) setState(() => _opening = null);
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
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: color('background'),
          title: Text(label('title')),
          contentPadding: const EdgeInsets.all(16),
          content: SingleChildScrollView(
            child: AbsorbPointer(
              absorbing: saving,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(3),
                        child: Text(label('type'), style: TextStyle(color: color('accent'))),
                      ),
                      Flexible(
                        child: DropdownButton<int>(
                          value: type,
                          isExpanded: true,
                          items: [
                            for (var i = 0; i < types.length; i++)
                              DropdownMenuItem(value: i, child: Text(types[i])),
                          ],
                          onChanged: (value) => update(() => type = value!),
                        ),
                      ),
                    ],
                  ),
                  TextFormField(
                    initialValue: name,
                    maxLines: null,
                    onChanged: (value) => name = value,
                    decoration: InputDecoration(labelText: label('name')),
                  ),
                  TextFormField(
                    initialValue: url,
                    maxLines: null,
                    onChanged: (value) => url = value,
                    decoration: const InputDecoration(labelText: 'Url'),
                  ),
                  if (failure != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(failure!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: Text(label('cancel'), style: TextStyle(color: color('accent'))),
            ),
            TextButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (saving) return;
                      update(() {
                        saving = true;
                        failure = null;
                      });
                      try {
                        await widget.save(row, name, url, type);
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted) {
                          update(() {
                            saving = false;
                            failure = e is FormatException ? e.message : '$e';
                          });
                        }
                      }
                    },
              child: Text(label('ok'), style: TextStyle(color: color('accent'))),
            ),
          ],
        ),
      ),
    );
  }

  void _move(int from, int to) {
    if (_moving || from == to || from < 0 || to < 0 || from >= _rows.length || to >= _rows.length) return;
    final order = [for (final row in _rows) row['id'] as int];
    final original = _dragOrder;
    _dragOrder = null;
    if (original != null && !listEquals(original, order)) return;
    _moving = true;
    setState(() => _rows.insert(to, _rows.removeAt(from)));
    _send(() => widget.move(order, order[from], order[to])).whenComplete(() {
      _moving = false;
    });
  }

  Widget _row(BuildContext context, int index) {
    final row = _rows[index];
    final type = row['type'] as int;
    final accent = color('accent');
    return ReorderableDelayedDragStartListener(
      key: ValueKey(row['id']),
      index: index,
      child: InkWell(
        onTap: _opening == null ? () => _open(row) : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(3),
                      child: Text(row['name'], style: TextStyle(fontSize: 16, height: 1.5, color: color('text'))),
                    ),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                          child: Text(
                            types[type >= 0 && type < types.length ? type : 0],
                            style: TextStyle(
                              fontSize: 12,
                              height: 17 / 12,
                              color: accent.computeLuminance() > .22 ? Colors.black : Colors.white,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(padding: const EdgeInsets.all(3), child: _url(row['url'])),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_opening == row['id']) const SizedBox.square(dimension: 20, child: CircularProgressIndicator()),
              SizedBox.square(
                dimension: 36,
                child: IconButton(
                  tooltip: label('edit'),
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.edit_outlined, color: color('text')),
                  onPressed: () => _edit(context, row),
                ),
              ),
              SizedBox.square(
                dimension: 36,
                child: PopupMenuButton<String>(
                  tooltip: label('more'),
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_vert, color: color('text')),
                  itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text(label('delete')))],
                  onSelected: (method) => _send(() => widget.delete(row)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _url(String url) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(
        context,
      ).style.copyWith(fontSize: 12, height: 17 / 12, letterSpacing: .4, color: color('secondary'));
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
    },
  );

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: TextButton(onPressed: _load, child: Text(_error!)),
        ),
      );
    }
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ReaderTheme(
      config: widget.colors,
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: color('background'),
          appBar: AppBar(
            title: Text(label('title')),
            actions: [
              IconButton(tooltip: label('add'), icon: const Icon(Icons.add), onPressed: () => _edit(context)),
            ],
          ),
          body: _rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      label('empty'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: color('secondary')),
                    ),
                  ),
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: _rows.length,
                  onReorderItem: _move,
                  onReorderStart: (_) => _dragOrder = [for (final row in _rows) row['id'] as int],
                  itemBuilder: _row,
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                ),
        ),
      ),
    );
  }
}
