import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'rss_document.dart';
import 'reader_theme.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({
    super.key,
    required this.groups,
    required this.open,
    required this.edit,
    required this.remove,
    required this.deleteGroup,
    required this.clear,
  });
  final Future<Map> Function() groups;
  final Future<void> Function(Map) open, edit, remove;
  final Future<void> Function(String) deleteGroup;
  final Future<void> Function() clear;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> with TickerProviderStateMixin {
  TabController? _tabs;
  Map<String, dynamic> _groups = {};
  List<String> _names = [];
  int _generation = 0;
  bool _failed = false;

  static const _fallbacks = {
    'title': '收藏夹',
    'group': '分组',
    'prompt': '提醒',
    'confirm': '是否确认删除？',
    'yes': '是',
    'no': '否',
    'deleteGroup': '删除当前分组',
    'deleteAll': '删除全部',
    'all': '全部',
    'favorite': '收藏',
    'cover': '封面',
  };

  String label(String key) => context.label(switch (key) {
    'title' => 'favorites',
    'prompt' => 'draw',
    'confirm' => 'sure_del',
    'deleteGroup' => 'delete_select_group',
    'deleteAll' => 'delete_all',
    'cover' => 'img_cover',
    _ => key,
  }, _fallbacks[key]!);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final groups = Map<String, dynamic>.from(await widget.groups());
      if (!mounted || generation != _generation) return;
      final names = groups.keys.toList();
      if (_tabs == null || !listEquals(names, _names)) {
        final old = _tabs?.index ?? 0;
        final index = _names.isEmpty ? -1 : names.indexOf(_names[old]);
        _tabs?.dispose();
        _tabs = TabController(
          length: names.length,
          vsync: this,
          initialIndex: index >= 0
              ? index
              : old < names.length
              ? old
              : 0,
        );
      }
      setState(() {
        _groups = groups;
        _names = names;
        _failed = false;
      });
    } on Exception {
      if (mounted && generation == _generation) setState(() => _failed = true);
    }
  }

  Future<void> _invoke(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _remove(String action, [Map<String, dynamic>? item]) async {
    if (_names.isEmpty && action == 'deleteGroup') return;
    final current = _names.isEmpty ? null : _names[_tabs!.index];
    final target = switch (action) {
      'delete' => '<${item!['title']}>',
      'deleteGroup' => '<$current>${label('group')}',
      _ => '<${label('all')}>${label('favorite')}',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label('prompt')),
        content: Text('${label('confirm')}\n$target'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _invoke(switch (action) {
        'deleteGroup' => () => widget.deleteGroup(current!),
        'delete' => () => widget.remove(item!),
        _ => widget.clear,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(
        body: Center(
          child: IconButton(
            tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ),
      );
    }
    if (_tabs == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(label('title')),
        actions: [
          PopupMenuButton<int>(
            icon: const Icon(Icons.groups),
            tooltip: label('group'),
            onSelected: (index) => _tabs!.animateTo(index),
            itemBuilder: (_) => [
              for (final (i, name) in _names.indexed)
                PopupMenuItem(value: i, child: Text(name.isEmpty ? context.label('no_group', '未分组') : name)),
            ],
          ),
          SizedBox(
            width: 40,
            child: PopupMenuButton<String>(
              onSelected: _remove,
              itemBuilder: (_) => [
                for (final key in ['deleteGroup', 'deleteAll']) PopupMenuItem(value: key, child: Text(label(key))),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_names.length > 1)
              TabBar(
                controller: _tabs,
                isScrollable: true,
                labelColor: Theme.of(context).colorScheme.onSurface,
                indicatorColor: Theme.of(context).colorScheme.primary,
                tabs: [for (final name in _names) Tab(text: name.isEmpty ? context.label('no_group', '未分组') : name)],
              ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  for (final name in _names)
                    ListView.builder(
                      key: PageStorageKey(name),
                      itemCount: _groups[name].length,
                      itemBuilder: (context, i) => Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: _article(_groups[name][i])),
                              IconButton(
                                tooltip: context.label('edit', '编辑收藏'),
                                onPressed: () =>
                                    _invoke(() => widget.edit({..._groups[name][i] as Map, 'group': name})),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            ],
                          ),
                          const ReaderDivider(),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _article(Map<String, dynamic> item) {
    final image = item['image'] as String?;
    return InkWell(
      onTap: () => _invoke(() => widget.open(item)),
      onLongPress: () => _remove('delete', item),
      child: SizedBox(
        height: 100,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 17),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        item['title'],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      item['pubDate'] ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (image != null && image.trim().isNotEmpty)
                _Cover(key: ValueKey((item['origin'], item['link'], image)), item: item, label: label('cover')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatefulWidget {
  const _Cover({super.key, required this.item, required this.label});
  final Map<String, dynamic> item;
  final String label;
  @override
  State<_Cover> createState() => _CoverState();
}

class _CoverState extends State<_Cover> {
  VoidCallback? _cancel;
  late final image = rssImage(widget.item['image'], const {}, cancel: (cancel) => _cancel = cancel);

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: image,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Image.memory(
          bytes,
          width: 94,
          height: 68,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
          semanticLabel: widget.label,
        ),
      );
    },
  );
}
