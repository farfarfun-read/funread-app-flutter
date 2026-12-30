import 'package:flutter/material.dart';

import 'reader_theme.dart';

int visibleShelfGroup(List<Map> groups, Map options) {
  final current = options['group'];
  if (current is int && groups.any((g) => g['groupId'] == current)) return current;
  if (options['folders'] == true) return -100;
  if (groups.isEmpty) return -1;
  final position = options['saveTabPosition'];
  return groups[position is int && position >= 0 && position < groups.length ? position : 0]['groupId'];
}

class ShelfView extends StatefulWidget {
  const ShelfView({super.key, required this.config, required this.data, required this.scroll, required this.loading,
    this.onNextPage, required this.invoke, required this.cover});

  final Map config;
  final Map data;
  final ScrollController scroll;
  final Set<String> loading;
  final VoidCallback? onNextPage;
  final Future<void> Function(String method, [Object? value]) invoke;
  final Widget Function(Map item) cover;

  @override
  State<ShelfView> createState() => _ShelfViewState();
}

class _ShelfViewState extends State<ShelfView> {
  Map get config => widget.config;
  Map get data => widget.data;
  ScrollController get scroll => widget.scroll;
  Set<String> get loading => widget.loading;
  VoidCallback? get onNextPage => widget.onNextPage;
  Future<void> invoke(String method, [Object? value]) => widget.invoke(method, value);
  Widget cover(Map item) => widget.cover(item);
  Color color(String key) => Color(config[key] as int);
  String label(String key) => config['labels'][key] as String;
  Future<void> tab(int id) => invoke('tab', {'id': id, 'count': (data['items'] as List).length});
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final items = data['items'] as List;
    final layout = data['layout'] as int;
    final tabs = data['tabs'] as List;
    final background = config['transparentPage'] == 1 ? Colors.transparent : color('background');
    final size = readerTextSize(context, 14);
    final dark = readerBrightness(color('primary')) == Brightness.dark;
    final secondary = switch (config['background']) {
      0xfff6f7fb => Colors.black54,
      0xff161b29 => Colors.white70,
      _ => color('secondary'),
    };
    Widget body = items.isEmpty
        ? Center(child: Padding(padding: const EdgeInsets.all(16),
            child: Text(label('empty'), textAlign: TextAlign.center, textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: size, height: 1.4, letterSpacing: 0, color: secondary))))
        : _list(items, layout);
    if (items.isNotEmpty && data['fast'] == true) {
      body = Scrollbar(controller: scroll, interactive: true, child: body);
    }
    if (items.isNotEmpty && data['refresh'] == true) {
      body = RefreshIndicator(color: color('accent'), onRefresh: () => invoke('refresh'), child: body);
    }
    if (tabs.length > 1) {
      body = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => _drag = 0,
        onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
        onHorizontalDragEnd: (details) {
          final speed = details.primaryVelocity ?? 0;
          if (_drag.abs() < 48 && speed.abs() < 400) return;
          final direction = speed.abs() >= 400 ? speed : _drag;
          final index = (data['position'] as int) + (direction < 0 ? 1 : -1);
          if (index == tabs.length) {
            onNextPage?.call();
          } else if (index >= 0 && index < tabs.length) {
            tab(tabs[index]['id']);
          }
        },
        child: body,
      );
    }
    final actions = Map<int, String>.from(config['actions']);
    return ReaderTheme(
      config: config,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: tabs.isEmpty ? 16 : 12,
          title: _title(data, tabs, size, dark),
          actions: [
            IconButton(tooltip: label('search'), icon: config['icon'] == null
                ? const ImageIcon(AssetImage('assets/navigation/search.png')) : ImageIcon(MemoryImage(config['icon'])),
              onPressed: () => invoke('item', config['search'])),
            SizedBox(width: 40, child: readerMenuButton<int>(
              tooltip: label('more'),
              icon: Transform.translate(offset: const Offset(-2, 0),
                child: Icon(Icons.more_vert, color: dark ? Colors.white70 : Colors.black54)),
              onSelected: (id) => invoke('item', id),
              itemBuilder: (_) => [
                for (final action in actions.entries)
                  PopupMenuItem(
                    value: action.key, padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      if (config['icons']?[action.key] case final String icon) ...[
                        ImageIcon(AssetImage('assets/navigation/$icon.png'), color: color('text')),
                        const SizedBox(width: 8),
                      ],
                      Expanded(child: Text(action.value)),
                    ]),
                  ),
              ],
            )),
          ],
        ),
        body: body,
      ),
    );
  }

  Widget _title(Map data, List tabs, double size, bool dark) {
    if (tabs.isEmpty) {
      final folder = data['folderTitle'] as String;
      return Text(folder.isEmpty ? label('title') : "${label('title')}($folder)",
        maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final selected = dark ? Colors.white : Colors.black87;
    return DefaultTabController(
      key: ValueKey(data['position']),
      length: tabs.length,
      initialIndex: data['position'],
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        indicatorSize: TabBarIndicatorSize.label,
        indicatorColor: color('accent'),
        labelColor: selected,
        textScaler: TextScaler.noScaling,
        labelStyle: TextStyle(fontSize: size, height: 1.4, letterSpacing: 0, fontWeight: FontWeight.bold),
        unselectedLabelColor: dark ? Colors.white70 : Colors.black54,
        onTap: (index) => tab(tabs[index]['id']),
        tabs: [
          for (final tab in tabs)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: () => invoke('editFolder', tab['id']),
              child: Tab(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 100),
                child: Text(tab['name'], maxLines: 1, overflow: TextOverflow.ellipsis))),
            ),
        ],
      ),
    );
  }

  Widget _list(List items, int layout) {
    Widget tile(BuildContext context, int index) {
      final item = items[index] as Map;
      final folder = item['folder'];
      final id = folder ?? item['key'];
      return InkWell(
        key: ValueKey(id),
        onTap: () => folder == null ? invoke('read', {'group': data['group'], 'key': id}) : invoke('folder', id),
        onLongPress: () => folder == null ? invoke('info', {'group': data['group'], 'key': id}) : invoke('editFolder', id),
        child: layout == 0 ? _row(item) : _grid(item),
      );
    }
    if (layout == 0) {
      return ListView.builder(
        padding: EdgeInsets.zero, controller: scroll, physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length, itemBuilder: tile,
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      final columns = layout + 2;
      final width = constraints.maxWidth / columns;
      return GridView.builder(
        padding: EdgeInsets.zero, controller: scroll, physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: (width - 20).clamp(0, width) * 1.4 + 26 + MediaQuery.textScalerOf(context).scale(40),
        ),
        itemCount: items.length, itemBuilder: tile,
      );
    });
  }

  Widget _cover(Map item) => Semantics(
    image: true, label: label('cover'), child: cover(item),
  );

  Widget _badge(Map item) {
    if (item['online'] == true && loading.contains(item['key'])) {
      return SizedBox.square(dimension: 20, child: CircularProgressIndicator(color: color('accent'), strokeWidth: 1));
    }
    final unread = item['unread'] ?? 0;
    if (unread == 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color(item['highlight'] == true ? 'accent' : 'secondary'),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 11)),
    );
  }

  Widget _row(Map item) {
    final secondary = color('secondary');
    Widget detail(IconData icon, String? text, [String? time]) => Row(children: [
      Icon(icon, size: 15, color: secondary),
      const SizedBox(width: 4),
      Expanded(child: Text(text ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: secondary, fontSize: 13))),
      if (time != null) Text(time, style: TextStyle(color: secondary, fontSize: 13)),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Row(children: [
        SizedBox(width: 66, height: 92.4, child: _cover(item)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
          Row(children: [
            Expanded(child: Text(item['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, color: color('text')))),
            _badge(item),
          ]),
          if (item['folder'] == null) ...[
            detail(Icons.person_outline, item['author'], item['time']),
            detail(Icons.bookmark_border, item['current']),
            detail(Icons.update, item['latest']),
          ],
        ])),
      ]),
    );
  }

  Widget _grid(Map item) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    child: Column(children: [
      AspectRatio(aspectRatio: 5 / 7, child: Stack(fit: StackFit.expand, children: [
        _cover(item), Align(alignment: AlignmentDirectional.topEnd, child: _badge(item)),
      ])),
      const SizedBox(height: 4),
      Flexible(child: Text(item['name'], textAlign: TextAlign.center,
        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: color('text')))),
    ]),
  );
}
