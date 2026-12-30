import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'source_buttons.dart';

const exploreChannel = MethodChannel('funread/explore');

Map sourceRef(Map item) => {'key': item['key'], 'revision': item['revision']};

Future<String?> homeSourceMenu(
  BuildContext context, BuildContext tile, Map item, bool explore, String Function(String) label,
) async {
  final box = tile.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final origin = explore ? Offset(10, box.size.height) : Offset(box.size.width / 2 - 25, 66);
  final anchor = box.localToGlobal(origin, ancestor: overlay);
  final menu = explore
      ? ['edit', 'top', if (item['login'] == true) 'login', 'search', 'refresh', 'delete']
      : ['top', 'edit', 'disable', 'delete'];
  final action = await showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(anchor & Size.zero, Offset.zero & overlay.size),
    items: [
      for (final key in menu)
        PopupMenuItem(value: key, child: Text(label(key))),
    ],
  );
  if (!context.mounted || action == null) return null;
  if (action == 'delete') {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label('prompt')),
        content: Text('${label('confirm')}\n${item['name']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return null;
  }
  return action;
}

class ExploreList extends StatefulWidget {
  const ExploreList({
    super.key, required this.items, required this.onMenu, required this.empty, required this.load, required this.open,
    required this.eInk, required this.text, required this.secondary, required this.accent,
  });
  final List<Map> items;
  final Future<List<Map>?> Function(Map item) load;
  final Future<void> Function(Map item, String title, String url) open;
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
    final previous = oldWidget.items.where((e) => e['key'] == key).firstOrNull;
    if (source == null) {
      _expanded = null;
    } else if (source['updated'] != previous?['updated'] ||
        (_kinds == null && source['revision'] != previous?['revision'])) {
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
    final item = widget.items.where((e) => e['key'] == key).firstOrNull;
    if (_expanded != key || item == null) return;
    final request = ++_request;
    setState(() => _kinds = null);
    _align();
    List<Map>? rows;
    try {
      rows = await widget.load(item);
    } on PlatformException catch (e) {
      rows = [{'title': 'ERROR:${e.code}', 'url': e.message}];
    } catch (error) {
      rows = [{'title': 'ERROR:', 'url': '$error'}];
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
      final item = widget.items.where((e) => e['key'] == _expanded).firstOrNull;
      if (item == null) return;
      await widget.open(item, title, url);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return Center(child: Text(widget.empty, style: TextStyle(fontSize: 14, letterSpacing: 0, color: widget.secondary)));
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

  Widget _categories(double width) => sourceButtons(context, width, _kinds!, widget.text, _open);
}
