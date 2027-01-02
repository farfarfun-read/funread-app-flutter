import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'source_buttons.dart';
import 'wait.dart' show RotatingArcs;

const exploreChannel = MethodChannel('funread/explore');

Map sourceRef(Map item) => {'key': item['key'], 'revision': item['revision']};

Future<String?> homeSourceMenu(
  BuildContext context, BuildContext tile, Map item, bool explore, String Function(String) label, {
  Map? colors,
}) async {
  final box = tile.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final origin = explore ? Offset(0, box.size.height) : Offset(box.size.width / 2 - 25, 66);
  final anchor = box.localToGlobal(origin, ancestor: overlay);
  final menu = explore
      ? ['edit', 'top', if (item['login'] == true) 'login', 'search', 'refresh', 'delete']
      : ['top', 'edit', 'disable', 'delete'];
  final items = [for (final key in menu) PopupMenuItem(value: key, child: Text(label(key)))];
  final action = explore
      ? await readerToolbarMenu<String>(context: context, anchor: anchor, rowHeight: box.size.height,
          items: items, color: colors == null ? null : Color(colors['background']))
      : await showMenu<String>(context: context,
          position: RelativeRect.fromRect(anchor & Size.zero, Offset.zero & overlay.size), items: items);
  if (!context.mounted || action == null) return null;
  if (action == 'delete') {
    Widget prompt(BuildContext dialog) {
      final content = Text('${label('confirm')}\n${item['name']}');
      final actions = [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(label('no'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(label('yes'))),
      ];
      return colors == null ? AlertDialog(title: Text(label('prompt')), content: content, actions: actions)
          : readerAlert(colors, label('prompt'), content, actions);
    }
    final confirmed = await readerDialog<bool>(context: context, builder: prompt);
    if (confirmed != true || !context.mounted) return null;
  }
  return action;
}

class ExploreFooter extends StatelessWidget {
  const ExploreFooter({super.key, required this.loading, required this.text, required this.onTap,
    required this.accent, required this.secondary});
  final bool loading;
  final String text;
  final VoidCallback onTap;
  final Color accent, secondary;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: loading ? null : onTap,
    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Center(
      child: loading ? RotatingArcs(accent, compact: true)
          : Padding(padding: const EdgeInsets.all(10), child: Text(text.replaceAll('\n', ' '), textAlign: TextAlign.center,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: secondary, fontSize: 14, height: 22 / 14, letterSpacing: 0))),
    )),
  );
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
    if (widget.items.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(16),
        child: Text(widget.empty, textAlign: TextAlign.center, style: TextStyle(
          fontSize: 14, height: 22 / 14, letterSpacing: 0, color: widget.secondary))));
    }
    final night = Theme.of(context).brightness == Brightness.dark;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      itemCount: widget.items.length,
      itemBuilder: (context, i) {
        final item = widget.items[i];
        final key = item['key'] as String;
        final expanded = key == _expanded;
        return Column(key: expanded ? _header : null, children: [
          const SizedBox(height: 12),
          Material(
            color: Color(night ? 0x10ffffff : 0x10000000), borderRadius: BorderRadius.circular(6),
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
                  Expanded(child: Text(item['name'], style: TextStyle(
                    fontSize: 14, height: 22 / 14, letterSpacing: 0, color: widget.text))),
                  if (expanded && _kinds == null) ...[
                    SizedBox.square(dimension: 20, child: FittedBox(child: RotatingArcs(widget.accent, compact: true))),
                    const SizedBox(width: 4),
                  ],
                  RotatedBox(quarterTurns: expanded ? 0 : -1, child: ImageIcon(
                    const AssetImage('assets/navigation/arrow_down.png'), color: widget.secondary, size: 20)),
                ]),
              ),
            )),
          ),
          if (expanded && _kinds != null && _kinds!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 11, 11, 3),
              child: LayoutBuilder(builder: (context, constraints) => _categories(constraints.maxWidth)),
            ),
        ]);
      },
    );
  }

  Widget _categories(double width) => sourceButtons(context, width, _kinds!, widget.text, _open);
}
