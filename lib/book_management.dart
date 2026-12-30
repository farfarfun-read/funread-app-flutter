import 'package:flutter/gestures.dart' show DragStartBehavior, HitTestResult;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;

import 'api.dart';
import 'app_labels.dart';
import 'change_source.dart';
import 'number_picker.dart';
import 'reader_theme.dart';
import 'search_scope.dart';
import 'selection_bar.dart';

class BookManagement extends StatefulWidget {
  const BookManagement({super.key, required this.library, required this.colors, required this.options,
    required this.group, required this.action, required this.confirm});

  final Library library;
  final Map colors, options;
  final int group;
  final Future<void> Function(String, List<Map>) action;
  final Future<bool> Function(String) confirm;

  @override
  State<BookManagement> createState() => _ManagementState();
}

class _ManagementState extends State<BookManagement> {
  final _search = TextEditingController();
  final _selected = <String>{};
  final _scroll = ScrollController();
  EdgeDraggingAutoScroller? _autoScroll;
  Offset? _pointer;
  int? _anchor;
  int _end = 0;
  bool _checking = false;
  late int _group = widget.group;
  List<Map> _groups = [], _books = [], _visible = [];
  int _revision = 0;
  bool _busy = true, _manual = false, _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _stopSlide();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _filter() {
    _stopSlide();
    final query = _search.text;
    _revision++;
    _visible = [for (final row in _books)
      if (query.isEmpty || const ['name', 'author', 'originName', 'origin', 'kind', 'intro']
          .any((key) => (row[key] as String?)?.contains(query) == true)) row];
  }

  Future<void> _load() async {
    final request = ++_revision;
    try {
      final db = widget.library;
      final groups = await db.groups(all: true);
      if (!mounted || request != _revision) return;
      final group = groups.any((g) => g['groupId'] == _group) || _group == -100 ? _group : -1;
      final int sort = groups.where((g) => g['groupId'] == group).firstOrNull?['bookSort'] ?? -1;
      final order = sort >= 0 && sort <= 5 ? sort : widget.options['sort'] ?? 0;
      final shelf = await db.shelf({'group': group, 'sort': order, 'folders': false, 'showTime': false, 'showUnread': false});
      if (!mounted || request != _revision) return;
      final books = {for (final row in await db.books()) row['bookUrl']: row};
      if (!mounted || request != _revision) return;
      setState(() {
        _group = group;
        _groups = groups;
        _manual = order == 3;
        _books = [for (final item in shelf) if (books[item['key']] case final Map row) row];
        _selected.retainAll(books.keys);
        _filter();
        _error = null;
        _busy = false;
      });
    } catch (error) {
      if (!mounted || request != _revision) return;
      setState(() {
        _error = '$error';
        _busy = false;
      });
    }
  }

  Future<void> _execute(String action, List<Map> rows) async {
    if (_busy || _dirty && action != 'order') return;
    setState(() => _busy = true);
    try {
      if (action == 'order') {
        await widget.library.orderBooks(rows);
        _dirty = false;
      } else {
        await widget.action(action, rows);
      }
      if (mounted) await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  void _toggle(Map row) {
    final String key = row['bookUrl'];
    if (!_selected.add(key)) _selected.remove(key);
  }

  void _stopSlide() {
    _autoScroll?.stopAutoScroll();
    _autoScroll = null;
    _pointer = null;
    _anchor = null;
  }

  void _slide() {
    if (!mounted || _pointer == null || !_scroll.hasClients || _dirty || _busy) return;
    final scrollable = _scroll.position.context as ScrollableState;
    final box = scrollable.context.findRenderObject() as RenderBox;
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    if (bounds.height < 4) return;
    final point = Offset(bounds.center.dx, _pointer!.dy.clamp(bounds.top + 1, bounds.bottom - 1));
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, point, View.of(context).viewId);
    for (final hit in hits.path) {
      if (hit.target case RenderMetaData(metaData: (_ManagementState page, int index)) when page == this) {
        final first = _anchor == null;
        if (first) {
          _anchor = _end = index;
          _checking = !_selected.contains(_visible[index]['bookUrl']);
        }
        if (first || index != _end) {
          setState(() {
            final start = _anchor!;
            final low = index < start ? index : start, high = index > start ? index : start;
            for (var i = _end < index ? _end : index; i <= (_end > index ? _end : index); i++) {
              final String key = _visible[i]['bookUrl'];
              if ((i >= low && i <= high) == _checking) {
                _selected.add(key);
              } else {
                _selected.remove(key);
              }
            }
            _end = index;
          });
        }
        break;
      }
    }
    _autoScroll ??= EdgeDraggingAutoScroller(scrollable, velocityScalar: 25, onScrollViewScrolled: _slide);
    _autoScroll!.startAutoScrollIfNecessary(Rect.fromCenter(center: point, width: 1,
      height: bounds.height.clamp(1.0, 80.0)));
  }

  Widget _list() => Stack(fit: StackFit.expand, children: [
    ReorderableListView.builder(
      scrollController: _scroll, buildDefaultDragHandles: false, itemCount: _visible.length, itemBuilder: _item,
      onReorderItem: (from, to) {
        if (!_manual || from == to) return;
        _stopSlide();
        setState(() {
          _visible.insert(to, _visible.removeAt(from));
          _dirty = true;
        });
      }),
    if (!_dirty) PositionedDirectional(start: 16, width: 34, top: 0, bottom: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent, dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (event) { _pointer = event.globalPosition; _slide(); },
        onVerticalDragUpdate: (event) { _pointer = event.globalPosition; _slide(); },
        onVerticalDragEnd: (_) => _stopSlide(), onVerticalDragCancel: _stopSlide,
      )),
  ]);

  Widget _bar() {
    final selected = _visible.where((row) => _selected.contains(row['bookUrl'])).toList();
    final all = selected.isNotEmpty && selected.length == _visible.length;
    final menu = {
      'delete': context.label('delete', '删除'),
      'enable': context.label('allow_update', '允许更新'),
      'disable': context.label('disable_update', '禁止更新'),
      'add': context.label('add_to_group', '加入分组'),
      'change': context.label('change_source_batch', '批量换源'),
      'clear': context.label('clear_cache', '清理缓存'),
      'interval': context.label('check_selected_interval', '选中所选区间'),
      'export': context.label('export_bookshelf', '导出书单'),
    };
    return SelectionBar(
      config: {
        ...widget.colors, 'bottom': widget.colors['bottom'] ?? widget.colors['background'],
        'bottomText': widget.colors['text'], 'disabled': Theme.of(context).disabledColor.toARGB32(), 'elevation': 0,
        'labels': {'inverse': context.label('revert_selection', '反选'), 'more': '批量操作'},
      },
      selection: {
        'enabled': selected.isNotEmpty, 'all': all, 'revision': _revision,
        'count': selectionCount(context, selected.length, _visible.length),
      },
      mainLabel: context.label('move_to_group', '移入分组'),
      menu: menu.values.toList().asMap(),
      send: (action) {
        if (action == 'main') {
          if (selected.isNotEmpty) _execute('move', selected);
          return;
        }
        setState(() {
          if (action == 'inverse') {
            _visible.forEach(_toggle);
          } else if (all) {
            _selected.clear();
          } else {
            _selected.addAll(_visible.map((row) => row['bookUrl'] as String));
          }
        });
      },
      onMenu: (index, revision) {
        if (revision != _revision || selected.isEmpty) return;
        final action = menu.keys.elementAt(index);
        if (action == 'interval') {
          setState(() {
            for (final row in _visible.getRange(_visible.indexOf(selected.first), _visible.indexOf(selected.last) + 1)) {
              _selected.add(row['bookUrl']);
            }
          });
        } else {
          _execute(action, selected);
        }
      },
    );
  }

  Widget _item(BuildContext context, int index) {
    final row = _visible[index];
    final String url = row['bookUrl'];
    final int mask = row['group'] ?? 0;
    final groups = [for (final g in _groups)
      if (g['groupId'] case final int id when (id > 0 || id == -9223372036854775808) && id & mask != 0)
        g['groupName']].join(',');
    final name = Text(row['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 15, color: Color(widget.colors['text'])));
    Widget detail(String text) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: Color(widget.colors['secondary'] ?? widget.colors['text'])));
    Widget button(String action, String label) => TextButton(
      style: TextButton.styleFrom(padding: const EdgeInsets.all(6), minimumSize: const Size(44, 40)),
      onPressed: _dirty ? null : () => _execute(action, [row]), child: Text(label),
    );
    void toggle() => setState(() => _toggle(row));
    return MetaData(key: ValueKey(url), metaData: (this, index), child: Material(
      color: Color(widget.colors['background']),
      child: InkWell(onTap: _dirty ? null : toggle, child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(6, 6, 6, 0), child: Row(children: [
          Checkbox(value: _selected.contains(url), onChanged: _dirty ? null : (_) => toggle()),
          Expanded(child: Column(children: [
            Row(children: [
              Flexible(flex: 2, child: _dirty || widget.options['openBookInfoByClickTitle'] == false ? name :
                InkWell(onTap: () => _execute('info', [row]), child: Padding(padding: const EdgeInsets.all(3), child: name))),
              if ((row['author'] ?? '').isNotEmpty) ...[const SizedBox(width: 12), Flexible(child: detail(row['author']))],
            ]),
            Row(children: [
              Flexible(child: detail(row['origin'] == 'loc_book' ? context.label('local_book', '本地书籍') : row['originName'] ?? '')),
              const SizedBox(width: 6),
              Expanded(child: detail(groups.isEmpty ? context.label('no_group', '未分组') : groups)),
              button('group', context.label('group', '分组')),
              button('delete', context.label('delete', '删除')),
            ]),
          ])),
          if (_manual) ReorderableDragStartListener(index: index,
            child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_handle))),
        ])),
        const Divider(height: 1),
      ])),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final group = _groups.where((row) => row['groupId'] == _group).firstOrNull;
    final title = "${context.label('screen', '筛选')} • ${group?['groupName'] ?? context.label('no_group', '未分组')}";
    final enabled = !_busy && !_dirty;
    return PopScope(
      canPop: !_busy && !_dirty,
      onPopInvokedWithResult: (done, _) async {
        if (!done && !_busy && _dirty && await widget.confirm('放弃未保存的排序？') && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        backgroundColor: Color(widget.colors['background']),
        appBar: AppBar(titleSpacing: 0, title: TextField(
          controller: _search, enabled: enabled, onChanged: (_) => setState(_filter),
          style: TextStyle(color: Theme.of(context).appBarTheme.foregroundColor, fontSize: 16),
          decoration: InputDecoration(hintText: title, border: InputBorder.none,
            hintStyle: TextStyle(color: Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .72)),
            suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: context.label('clear', '清空'),
              onPressed: !enabled ? null : () { _search.clear(); setState(_filter); }, icon: const Icon(Icons.close))),
        ), actions: [
          if (_dirty)
            IconButton(tooltip: '保存排序', onPressed: _busy ? null : () => _execute('order', _visible),
              icon: const Icon(Icons.save_outlined))
          else ...[
            PopupMenuButton<int>(enabled: enabled, tooltip: context.label('group', '分组'),
              icon: const Icon(Icons.folder_outlined),
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(context.label('group_manage', '分组管理'))),
                for (final row in _groups) PopupMenuItem(value: row['groupId'] as int, child: Text(row['groupName'])),
              ],
              onSelected: (id) {
                if (id == 0) {
                  _execute('groups', []);
                } else if (id != _group) {
                  setState(() { _group = id; _busy = true; });
                  _load();
                }
              }),
            PopupMenuButton<String>(enabled: enabled,
              onSelected: (action) => _execute(action, []),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'sources', child: Text(context.label('export_all_use_book_source', '导出所有书的书源'))),
                CheckedPopupMenuItem(value: 'title', checked: widget.options['openBookInfoByClickTitle'] != false,
                  child: Text(context.label('open_book_info_by_click_title', '点击书名打开详情'))),
              ]),
          ],
        ]),
        body: _busy ? const Center(child: CircularProgressIndicator())
            : _error != null ? Center(child: TextButton(onPressed: () { setState(() => _busy = true); _load(); },
                child: Text('$_error\n点击重试')))
            : _visible.isEmpty ? Center(child: Text(context.label('empty_msg', '暂无内容')))
            : _list(),
        bottomNavigationBar: enabled && _error == null ? _bar() : null,
      ),
    );
  }
}

Future<Map?> pickBatchSource(BuildContext context, Map colors, List<Map> sources, int delay,
    Future<void> Function(int) save) {
  final available = sources.where((s) => const SearchScope().accepts(s) && sourceBookType(s) != 128);
  var filter = '';
  return showDialog<Map>(context: context, builder: (dialog) => Dialog.fullscreen(
    child: ReaderTheme(config: colors, child: StatefulBuilder(builder: (_, update) {
      final rows = [for (final row in available)
        if (const ['bookSourceName', 'bookSourceGroup', 'bookSourceUrl']
            .any((key) => (row[key] as String?)?.toLowerCase().contains(filter) == true)) row];
      return Scaffold(
        appBar: AppBar(titleSpacing: 0, title: TextField(
          onChanged: (input) => update(() => filter = input.toLowerCase()),
          decoration: InputDecoration(hintText: context.label('search_book_source', '搜索书源')),
        ), actions: [
          PopupMenuButton<int>(itemBuilder: (_) => [
            PopupMenuItem(value: delay, child: Text(context.label('change_source_delay', '换源间隔'))),
          ], onSelected: (_) async {
            final value = await showNumberPicker(dialog, colors, {
              'title': context.label('change_source_delay', '换源间隔'), 'min': 0, 'max': 9999, 'value': delay,
              'labels': {'ok': context.label('ok', '确定'), 'cancel': context.label('cancel', '取消')},
            });
            if (value is int && dialog.mounted) {
              await save(value);
              if (dialog.mounted) update(() => delay = value);
            }
          }),
        ]),
        body: rows.isEmpty ? const Center(child: Text('未找到可搜索的书源')) : ListView.separated(
          itemCount: rows.length, separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, index) {
            final row = rows[index];
            final group = row['bookSourceGroup'] ?? '';
            return ListTile(title: Text("${row['bookSourceName']}${group.isEmpty ? '' : ' ($group)'}"),
              onTap: () => Navigator.pop(dialog, row));
          }),
      );
    })),
  ));
}
