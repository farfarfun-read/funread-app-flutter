import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';
import 'reader_cover.dart';

const _channel = MethodChannel('funread/shelf');

class ShelfScreen extends StatefulWidget {
  const ShelfScreen({super.key, this.onNextPage});
  final VoidCallback? onNextPage;

  @override
  State<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends State<ShelfScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _scroll = ScrollController();
  Map? _config;
  Map? _state;
  Map? _pending;
  bool _reading = false;
  Set<String> _loading = {};
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'artwork') {
        if (_config != null) setState(() => _config!['artwork'] = call.arguments);
      } else if (call.method == 'update') {
        _pending = call.arguments as Map;
        _loading = Set<String>.from(_pending!['loading']);
        unawaited(_reload());
      } else if (call.method == 'loading') {
        setState(() => _loading = Set<String>.from(call.arguments));
      } else if (call.method == 'top' && _scroll.hasClients) {
        if (_state?['eInk'] == true) {
          _scroll.jumpTo(0);
        } else {
          await _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      }
    });
    _configure();
  }

  Future<void> _configure() async {
    try {
      final data = await coverListConfig(_channel);
      if (!mounted) return;
      _config = data;
      if (_pending == null) {
        _pending = data['shelf'];
        _loading = Set<String>.from(_pending!['loading']);
      }
      await _reload();
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _reload() async {
    if (_reading || _config == null) return;
    _reading = true;
    try {
      while (mounted && _pending != null) {
        final data = _pending!;
        _pending = null;
        final store = await _channel.invokeMethod<int>('store');
        if (!mounted || _pending != null) continue;
        final rows = await compute(shelfRows, (store!, data));
        if (!mounted || (_pending != null && _pending!['group'] != data['group'])) continue;
        final changed = _state?['group'] != data['group'];
        data['items'] = [...data['folderRows'], ...rows];
        setState(() {
          _failed = false;
          _state = data;
        });
        if (changed && _scroll.hasClients) _scroll.jumpTo(0);
      }
    } on Exception {
      if (mounted) setState(() => _failed = true);
    } finally {
      _reading = false;
      if (mounted && _pending != null) unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _invoke(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_state == null || _failed) {
      return Center(child: _failed
          ? IconButton(onPressed: _configure, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator());
    }
    return ShelfView(config: _config!, data: _state!, scroll: _scroll, loading: _loading,
      onNextPage: widget.onNextPage, invoke: _invoke, cover: (item) => ReaderCover.row(_channel, _config!, item));
  }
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
    final background = color('background');
    Widget body = items.isEmpty
        ? Center(child: Padding(padding: const EdgeInsets.all(16),
            child: Text(label('empty'), textAlign: TextAlign.center, style: TextStyle(color: color('secondary')))))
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
          titleSpacing: tabs.isEmpty ? 16 : 0,
          title: _title(data, tabs),
          actions: [
            IconButton(tooltip: label('search'), icon: config['icon'] == null ? const Icon(Icons.search) : ImageIcon(MemoryImage(config['icon'])),
              onPressed: () => invoke('item', config['search'])),
            PopupMenuButton<int>(
              tooltip: label('more'),
              onSelected: (id) => invoke('item', id),
              itemBuilder: (_) => [
                for (final action in actions.entries)
                  PopupMenuItem(value: action.key, child: Text(action.value)),
              ],
            ),
          ],
        ),
        body: body,
      ),
    );
  }

  Widget _title(Map data, List tabs) {
    if (tabs.isEmpty) {
      final folder = data['folderTitle'] as String;
      return Text(folder.isEmpty ? label('title') : "${label('title')}($folder)",
        maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final dark = readerBrightness(color('primary')) == Brightness.dark;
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
