import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'api.dart' show importKind, importRoute;
import 'app_labels.dart';
import 'book_info.dart' show bookSecondary;
import 'library_sources.dart' show sourceImportAddress;
import 'reader_theme.dart';
import 'selection_bar.dart' show managementMenuButton;
import 'source_reader.dart' show cancellableSourceRequest, linkedJsonDocument, sourceUri;

const _subscriptionTypes = ['bookSource', 'rssSource', 'replaceRule'];

// RuleSubActivity passes the address through the corresponding import dialog.
// Only book and RSS source dialogs unwrap an app link. Keep the selected type.
({String target, String kind, bool inline}) ruleSubscriptionTarget(String value, int type) {
  if (type < 0 || type >= _subscriptionTypes.length) throw const FormatException('不支持的订阅类型');
  if (value.length > 8 << 20) throw const FormatException('订阅配置过大');
  final kind = _subscriptionTypes[type];
  var target = value.trim();
  try {
    if (RegExp(r'^(?:legado|funread|yuedu):', caseSensitive: false).hasMatch(target)) {
      final link = sourceImportAddress(target);
      if (link == null) throw const FormatException();
      final uri = Uri.parse(link);
      if (importRoute(uri) != kind) throw const FormatException();
      target = uri.queryParameters['src']!.trim();
    }
    final inline = target.startsWith('{') || target.startsWith('[');
    if (inline) {
      final data = jsonDecode(target);
      if (data is Map && data['sourceUrls'] is List && importKind(data.keys.cast<String>().toList()).isEmpty) {
        final urls = data['sourceUrls'] as List;
        if (type == 2 || urls.isEmpty) throw const FormatException();
        for (final url in urls) {
          if (url is! String) throw const FormatException();
          sourceUri(url);
        }
      } else {
        final rows = data is List ? data : [data];
        if (rows.isEmpty || rows.any((row) => row is! Map || importKind(row.keys.cast<String>().toList()) != kind)) {
          throw const FormatException();
        }
      }
    } else {
      sourceUri(target);
    }
    return (target: target, kind: kind, inline: inline);
  } on FormatException {
    // Do not echo private query strings, headers, or parser excerpts.
    throw const FormatException('订阅地址无效或与所选类型不符');
  }
}

Future<({String data, String expected})> readRuleSubscription(
  Map row, Future<List<Map>> Function() load, Future<String> Function(String) fetch, {
  Future<bool> Function(String origin)? confirmLink,
}) async {
  final selected = Map.of(row);
  final type = selected['type'];
  if (type is! int || selected['url'] is! String) throw const FormatException('不支持的订阅类型');
  final address = ruleSubscriptionTarget(selected['url'], type);
  Future<void> check() async {
    final current = await load();
    if (!current.any((item) => ['id', 'name', 'url', 'type'].every((key) => item[key] == selected[key]))) {
      throw const FormatException('规则订阅已变更，请重新选择');
    }
  }

  await check();
  if (address.inline) return (data: address.target, expected: address.kind);
  if (address.kind == 'replaceRule') {
    final data = await linkedJsonDocument(address.target, confirmLink ?? (_) async => false,
        fetch: fetch, label: '规则订阅', confirmedFirst: true, validate: check);
    if (data == null) throw const FormatException('已取消下载');
    return (data: data, expected: address.kind);
  }
  if (confirmLink != null && address.target != selected['url'].trim()) {
    if (!await confirmLink(Uri.parse(address.target).origin)) throw const FormatException('已取消下载');
    await check();
  }
  final String data;
  try {
    data = await fetch(address.target);
  } catch (_) {
    throw const FormatException('下载规则订阅失败');
  }
  await check();
  return (data: data, expected: address.kind);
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
    'ok' => 'dialog_confirm',
    'more' => 'more_menu',
    'empty' => 'rule_sub_empty_msg',
    _ => key,
  }, _labels[key]!);
  Color color(String key) => switch ((key, widget.colors[key])) {
    ('text', 0xff212121) => const Color(0xde000000),
    ('text', 0xffeeeeee) => Colors.white,
    ('secondary', _) => bookSecondary(widget.colors),
    _ => Color(widget.colors[key]),
  };
  List<String> get types => [
    context.label('rule_type_0', '书源'),
    context.label('rule_type_1', '订阅源'),
    context.label('rule_type_2', '替换规则'),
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
    final accent = color('accent');
    final choices = types;
    final style = TextStyle(fontSize: 16, letterSpacing: 0, color: color('text'));
    final dark = readerBrightness(color('background')) == Brightness.dark;
    final width = choices.map((name) => TextPainter.computeWidth(
      text: TextSpan(text: name, style: style), textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )).reduce((a, b) => a > b ? a : b).ceilToDouble();
    // The type menu is transparent outside its items. Keep the editor's scrim under it.
    await showDialog<void>(
      context: context, barrierColor: const Color(0x99000000),
      builder: (dialog) => StatefulBuilder(builder: (_, update) => readerAlert(
        widget.colors, label('title'),
        AbsorbPointer(
          absorbing: saving,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Padding(
                  padding: const EdgeInsets.all(3),
                  child: Text(label('type'), style: TextStyle(color: accent, fontSize: 14)),
                ),
                Flexible(child: PopupMenuButton<int>(
                  position: PopupMenuPosition.over,
                  tooltip: label('type'),
                  menuPadding: EdgeInsets.zero,
                  color: dark ? const Color(0xff303030) : const Color(0xfffafafa),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                  constraints: BoxConstraints.tightFor(width: width + 16),
                  onSelected: (value) => update(() => type = value),
                  itemBuilder: (_) => [
                    for (final (index, name) in choices.indexed)
                      PopupMenuItem(value: index, padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(name, style: style.copyWith(color: dark ? Colors.white : Colors.black))),
                  ],
                  child: SizedBox(width: width + 52, child: Row(children: [
                    const SizedBox(width: 8),
                    Expanded(child: Text(choices[type], maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                    Icon(Icons.arrow_drop_down, color: dark ? Colors.white70 : Colors.black54),
                  ])),
                )),
              ]),
              for (final address in [false, true])
                Padding(
                  padding: EdgeInsets.fromLTRB(4, address ? 0 : 2, 4, 0),
                  child: TextFormField(
                    initialValue: address ? url : name,
                    maxLines: null,
                    autocorrect: !address,
                    enableSuggestions: !address,
                    smartDashesType: address ? SmartDashesType.disabled : null,
                    smartQuotesType: address ? SmartQuotesType.disabled : null,
                    style: TextStyle(fontSize: 18, height: 1.5, letterSpacing: 0, color: color('text')),
                    textAlignVertical: TextAlignVertical.bottom,
                    cursorColor: accent,
                    onChanged: (value) => address ? url = value : name = value,
                    decoration: ruleInput(address ? 'Url' : label('name'), accent).copyWith(
                      alignLabelWithHint: true,
                      contentPadding: const EdgeInsets.only(top: 2, bottom: 3),
                      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(
                        color: (dark ? Colors.white : Colors.black).withValues(alpha: .47),
                      )),
                    ),
                  ),
                ),
              if (failure != null)
                Semantics(
                  liveRegion: true,
                  child: Text(failure!, style: TextStyle(color: Theme.of(dialog).colorScheme.error)),
                ),
            ],
          ),
        ),
        [
          TextButton(onPressed: saving ? null : () => Navigator.pop(dialog), child: Text(label('cancel'))),
          TextButton(
            onPressed: saving ? null : () async {
              if (saving) return;
              update(() {
                saving = true;
                failure = null;
              });
              try {
                await widget.save(row, name, url, type);
                if (dialog.mounted) Navigator.pop(dialog);
              } catch (e) {
                if (dialog.mounted) {
                  update(() {
                    saving = false;
                    failure = e is FormatException ? e.message : '$e';
                  });
                }
              }
            },
            child: Text(label('ok')),
          ),
        ],
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      )),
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
    final pending = _opening == row['id'] && ModalRoute.isCurrentOf(context) == true;
    return ReorderableDelayedDragStartListener(
      key: ValueKey(row['id']),
      index: index,
      child: InkWell(
        onTap: _opening == null ? () => _open(row) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 13),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(3, 1, 3, 3),
                      child: Text(row['name'], style: TextStyle(fontSize: 16, height: 1.5, letterSpacing: 0, color: color('text'))),
                    ),
                    LayoutBuilder(builder: (context, bounds) => Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          // Leave room for the beginning, ellipsis and end of the URL.
                          constraints: BoxConstraints(maxWidth: (bounds.maxWidth -
                              6 - 3 * MediaQuery.textScalerOf(context).scale(12)).clamp(0.0, bounds.maxWidth)),
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                          child: Text(
                            types[type >= 0 && type < types.length ? type : 0],
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              letterSpacing: 0,
                              color: accent.computeLuminance() > .22 ? Colors.black : Colors.white,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(padding: const EdgeInsets.all(3), child: _url(context, row['url'])),
                        ),
                      ],
                    )),
                  ],
                ),
              ),
              SizedBox.square(
                dimension: 36,
                child: pending
                    ? Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(color: accent)))
                    : IconButton(
                        tooltip: label('edit'),
                        padding: EdgeInsets.zero,
                        icon: ImageIcon(const AssetImage('assets/navigation/edit.png'), color: color('text')),
                        onPressed: () => _edit(context, row),
                      ),
              ),
              SizedBox.square(
                dimension: 36,
                child: managementMenuButton<String>(
                  tooltip: label('more'), text: color('text'), menu: {'delete': label('delete')},
                  onSelected: (_) => _send(() => widget.delete(row)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _url(BuildContext context, String url) => middleEllipsis(
    url.replaceAll('\n', ' '),
    DefaultTextStyle.of(context).style.copyWith(
      fontSize: 12, height: 1.5, letterSpacing: 0, color: color('secondary'),
    ),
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
                      style: TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0,
                        color: readerBrightness(color('background')) == Brightness.dark ? Colors.white70 : Colors.black54),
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
