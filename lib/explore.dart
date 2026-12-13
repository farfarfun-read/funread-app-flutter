import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const exploreChannel = MethodChannel('funread/explore');

class ExploreList extends StatefulWidget {
  const ExploreList({
    super.key, required this.items, required this.onMenu, required this.empty,
    required this.eInk, required this.text, required this.secondary, required this.accent,
  });
  final List<Map> items;
  final void Function(BuildContext, Map) onMenu;
  final String empty;
  final bool eInk;
  final Color text;
  final Color secondary;
  final Color accent;

  @override
  State<ExploreList> createState() => ExploreListState();
}

class ExploreListState extends State<ExploreList> {
  final _scroll = ScrollController();
  final _header = GlobalKey();
  String? _expanded;
  List<Map>? _kinds;
  int _request = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ExploreList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items == oldWidget.items) return;
    if (widget.items.isNotEmpty && oldWidget.items.firstOrNull?['key'] != widget.items.first['key']) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    final key = _expanded;
    if (key == null) return;
    final source = widget.items.where((e) => e['key'] == key).firstOrNull;
    if (source == null) {
      _expanded = null;
    } else if (source['updated'] != oldWidget.items.where((e) => e['key'] == key).firstOrNull?['updated']) {
      refresh(key);
    }
  }

  void compress() {
    if (_expanded != null) {
      setState(() => _expanded = null);
    } else if (_scroll.hasClients) {
      if (widget.eInk) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    }
  }

  void _align() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final header = _header.currentContext;
      if (header != null) Scrollable.ensureVisible(header);
    });
  }

  Future<void> refresh(String key) async {
    if (_expanded != key) return;
    final request = ++_request;
    setState(() => _kinds = null);
    _align();
    List<Map>? rows;
    try {
      rows = await exploreChannel.invokeListMethod<Map>('kinds', key);
    } on PlatformException catch (e) {
      rows = [{'title': 'ERROR:${e.code}', 'url': e.message}];
    }
    if (!mounted || request != _request || _expanded != key) return;
    setState(() => _kinds = rows ?? []);
    _align();
  }

  Future<void> _open(Map kind) async {
    final url = kind['url'] as String?;
    if (url == null || url.trim().isEmpty) return;
    final title = kind['title'] as String;
    if (title.startsWith('ERROR:')) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('ERROR'), scrollable: true, content: SelectableText(url),
          actions: [TextButton(onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).okButtonLabel))],
        ),
      );
      return;
    }
    try {
      await exploreChannel.invokeMethod<void>('open', {'key': _expanded, 'title': title, 'url': url});
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return Center(child: Text(widget.empty, style: TextStyle(color: widget.secondary)));
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      itemCount: widget.items.length,
      itemBuilder: (context, i) {
        final item = widget.items[i];
        final key = item['key'] as String;
        final expanded = key == _expanded;
        return Column(children: [
          const SizedBox(height: 12),
          Material(
            key: expanded ? _header : null,
            color: const Color(0x10000000), borderRadius: BorderRadius.circular(6),
            child: Builder(builder: (tile) => InkWell(
              onTap: () {
                if (expanded) return compress();
                _expanded = key;
                refresh(key);
              },
              onLongPress: () => widget.onMenu(tile, item),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(children: [
                  Expanded(child: Text(item['name'], style: TextStyle(fontSize: 14, color: widget.text))),
                  if (expanded && _kinds == null)
                    SizedBox.square(dimension: 20, child: CircularProgressIndicator(color: widget.accent, strokeWidth: 1)),
                  Icon(expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                    color: widget.secondary, size: 20),
                ]),
              ),
            )),
          ),
          if (expanded && _kinds != null && _kinds!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
              child: LayoutBuilder(builder: (context, constraints) => _categories(constraints.maxWidth)),
            ),
        ]);
      },
    );
  }

  Widget _categories(double width) {
    final style = TextStyle(fontSize: 14, color: widget.text);
    final rows = <Widget>[];
    final line = <({Map kind, double width, double grow})>[];
    var used = 0.0;
    var totalGrow = 0.0;
    void finishLine() {
      if (line.isEmpty) return;
      final extra = totalGrow > 0 ? math.max(0.0, width - used) / totalGrow : 0.0;
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
      rows.add(Row(spacing: 8, children: [
        for (final item in line)
          SizedBox(
            width: item.width + item.grow * extra,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Material(
                color: const Color(0x10000000), borderRadius: BorderRadius.circular(6),
                child: InkWell(
                  onTap: (item.kind['url'] as String?)?.trim().isNotEmpty == true
                      ? () => _open(item.kind) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
                    child: Text(item.kind['title'], style: style, maxLines: 1,
                      textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
            ),
          ),
      ]));
      line.clear();
      used = totalGrow = 0;
    }

    final painter = TextPainter(
      textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    for (final kind in _kinds!) {
      final basis = (kind['basis'] as num?)?.toDouble() ?? -1.0;
      final grow = math.max(0.0, (kind['grow'] as num?)?.toDouble() ?? 0.0);
      painter.text = TextSpan(text: kind['title'], style: style);
      painter.layout();
      final extent = basis >= 0 ? width * basis + 6 : painter.width.ceilToDouble() + 30;
      if (kind['wrap'] == true || used + 8 + extent > width) finishLine();
      final size = math.min(width, extent);
      used += (line.isEmpty ? 0 : 8) + size;
      totalGrow += grow;
      line.add((kind: kind, width: size, grow: grow));
    }
    painter.dispose();
    finishLine();
    return Column(children: rows);
  }
}
