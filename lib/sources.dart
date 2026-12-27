import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'number_picker.dart';
import 'explore.dart';
import 'reader_theme.dart';

const _rssChannel = MethodChannel('funread/rss');

class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key, required this.explore}) : picker = false;
  const SourcesScreen.picker({super.key}) : picker = true, explore = false;
  final bool picker;
  final bool explore;

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _explore = GlobalKey<ExploreListState>();
  late final _channel = widget.picker ? const MethodChannel('funread/sourcePicker')
      : widget.explore ? exploreChannel : _rssChannel;
  String _text = '';
  String _resultsFor = '';
  final _query = TextEditingController();
  final _focus = FocusNode();
  Map<dynamic, dynamic>? _config;
  List<String> _groups = [];
  List<Map> _items = [];
  int? _store;
  int _revision = -1;
  bool _loading = false;
  bool _pending = false;
  bool _failed = false;
  bool _loaded = false;

  Color color(String key) => Color(_config![key] as int);
  String label(String key) => _config!['labels'][key] as String;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      if (_query.text == _text) return;
      _text = _query.text;
      _refresh();
    });
    _channel.setMethodCallHandler((call) async {
      if (widget.picker && mounted && call.method == 'number' && _config != null) {
        return showNumberPicker(context, _config!, call.arguments);
      }
      if (widget.picker && mounted && call.method == 'dismissPicker' && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (call.method == 'blur') _focus.unfocus();
      if (call.method == 'compress') _explore.currentState?.compress();
      if (call.method == 'update') {
        final revision = call.arguments['revision'] as int;
        final store = call.arguments['store'] as int;
        if (_store == store && revision < _revision) return null;
        _store = store;
        _revision = revision;
        _refresh();
      }
      return null;
    });
    _configure();
  }

  Future<void> _refresh() async {
    _pending = true;
    if (_loading || _store == null) return;
    _loading = true;
    try {
      while (mounted && _pending) {
        _pending = false;
        final revision = _revision;
        try {
          final page = widget.picker ? 'picker' : widget.explore ? 'explore' : 'rss';
          final query = _text;
          final data = await compute(homeSources, (_store!, page, query));
          if (!mounted || _pending) continue;
          setState(() {
            _resultsFor = query;
            _loaded = true;
            _failed = false;
            _groups = List<String>.from(data['groups']);
            _items = List<Map>.from(data['items']);
            for (final row in _items) {
              row['revision'] = revision;
            }
          });
        } on FormatException {
          if (mounted && !_pending) setState(() => _failed = true);
        }
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> _configure() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (mounted && widget.picker) await _channel.invokeMethod<void>('ready');
      if (mounted) setState(() { _config = config; _failed = false; });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _invoke(String method, [Map? item]) async {
    try {
      await _channel.invokeMethod<void>(method, item == null ? null : sourceRef(item));
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? error.code)),
        );
      }
    }
  }

  void _search(String text) {
    _query.value = TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _menu(BuildContext tile, Map item) async {
    final box = tile.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final origin = widget.explore ? Offset(10, box.size.height) : Offset(box.size.width / 2 - 25, 66);
    final anchor = box.localToGlobal(origin, ancestor: overlay);
    final menu = widget.explore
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
    if (!mounted || action == null) return;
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
      if (confirmed != true || !mounted) return;
    }
    if (item['revision'] != _revision) return;
    await _invoke(action, item);
    if (mounted && action == 'refresh') _explore.currentState?.refresh(item['key']);
  }

  Widget _picker(Map config) => ReaderTheme(config: config, child: Material(
    color: color('background'),
    child: Column(children: [
      SizedBox(height: kToolbarHeight, child: AppBar(
        primary: false, automaticallyImplyLeading: false, titleSpacing: 16,
        title: ReaderSearchField(config: config, controller: _query, focusNode: _focus),
        actions: [PopupMenuButton<String>(
          tooltip: label('overflow'), onSelected: (key) => _invoke(key),
          itemBuilder: (_) => [PopupMenuItem(value: 'delay', child: Text(label('delay')))],
        )],
      )),
      // A new search starts at the first match with a fresh scroll position and semantics tree.
      Expanded(child: Scrollbar(key: ValueKey(_resultsFor), interactive: true, child: ListView.builder(
        padding: EdgeInsets.zero, itemCount: _items.length,
        itemBuilder: (_, i) {
          final item = _items[i];
          return InkWell(key: ValueKey(item['key']), onTap: () {
            if (!_loading && item['revision'] == _revision) _invoke('choose', item);
          }, child: Padding(
            padding: const EdgeInsets.all(16), child: Text(item['name'], maxLines: 1,
              overflow: TextOverflow.ellipsis, style: TextStyle(color: color('text'), fontSize: 14,
                height: 22 / 14, letterSpacing: 0)),
          ));
        },
      ))),
    ]),
  ));

  Widget _toolbar(Color foreground) => Row(children: [
    const SizedBox(width: 16),
    Expanded(child: Container(
      height: 30,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(35),
        color: const Color(0x10000000),
        border: Border.all(color: const Color(0x10000000), width: 0.5),
      ),
      child: TextField(
        controller: _query,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _focus.unfocus(),
        style: TextStyle(fontSize: 16, color: foreground),
        decoration: InputDecoration(
          hintText: label('title'), hintStyle: TextStyle(color: foreground),
          prefixIcon: Icon(Icons.search, color: foreground, size: 18),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          suffixIconConstraints: const BoxConstraints(maxHeight: 30, maxWidth: 36),
          suffixIcon: ValueListenableBuilder(
            valueListenable: _query,
            builder: (_, value, _) => value.text.isEmpty ? const SizedBox.shrink() : IconButton(
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              padding: EdgeInsets.zero, icon: Icon(Icons.close, size: 18, color: foreground),
              onPressed: () => _search(''),
            ),
          ),
          isDense: true, border: InputBorder.none, contentPadding: const EdgeInsets.only(top: 4),
        ),
      ),
    )),
    if (!widget.explore) IconButton(tooltip: label('favorites'), icon: const Icon(Icons.star),
      onPressed: () => _invoke('favorites')),
    PopupMenuButton<String>(
      tooltip: label('group'), icon: _config!['groupIcon'] == null ? const Icon(Icons.groups)
                  : ImageIcon(MemoryImage(_config!['groupIcon'])),
      onSelected: (value) {
        _search('group:$value');
        _focus.unfocus();
      },
      itemBuilder: (_) => [
        for (final group in _groups) PopupMenuItem(value: group, child: Text(group)),
      ],
    ),
    if (!widget.explore) IconButton(tooltip: label('settings'), icon: const Icon(Icons.settings),
      onPressed: () => _invoke('settings')),
  ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_config == null || _failed) {
      return Center(child: _failed
          ? IconButton(onPressed: _config == null || _store == null ? _configure : _refresh, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator());
    }
    if (widget.picker) return _picker(_config!);
    final background = color('background');
    final primary = color('primary');
    final foreground = readerBrightness(primary) == Brightness.dark
        ? Colors.white : Colors.black87;
    return Theme(
      data: ThemeData(brightness: readerBrightness(background), useMaterial3: false),
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 0, toolbarHeight: kToolbarHeight,
          shadowColor: const Color(0x55000000),
          elevation: (_config!['elevation'] as num?)?.toDouble(),
          backgroundColor: primary, foregroundColor: foreground,
          title: _toolbar(foreground),
        ),
        body: widget.explore ? ExploreList(
          key: _explore, items: _items, onMenu: _menu,
          empty: _loaded && _query.text.isEmpty ? label('empty') : '',
          eInk: _config!['eInk'] == true, text: color('text'),
          secondary: color('secondary'), accent: color('accent'),
        ) : GridView.builder(
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4, mainAxisExtent: 98 + MediaQuery.textScalerOf(context).scale(36),
          ),
          itemCount: _items.length + 1,
          itemBuilder: (_, index) => Builder(builder: (tile) {
            final item = index == 0 ? null : _items[index - 1];
            return InkWell(
              onTap: () => item == null ? _invoke('rules') : _invoke('open', item),
              onLongPress: item == null ? null : () => _menu(tile, item),
              child: Column(children: [
                const SizedBox(height: 16),
                ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox.square(
                  dimension: 50,
                  child: item == null
                      ? Image.asset('assets/image_funread.png', fit: BoxFit.cover, excludeFromSemantics: true)
                      : _Icon(key: ValueKey((item['key'], item['icon'], item['revision'])), item: item),
                )),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(item?['name'] ?? label('rules'), textAlign: TextAlign.center,
                    style: TextStyle(color: color('secondary'), fontSize: 13),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ]),
            );
          }),
        ),
      ),
    );
  }
}

class _Icon extends StatefulWidget {
  const _Icon({super.key, required this.item});
  final Map item;

  @override
  State<_Icon> createState() => _IconState();
}

class _IconState extends State<_Icon> {
  late final _image = widget.item['icon'] == null ? null
      : _rssChannel.invokeMethod<Uint8List>('icon', sourceRef(widget.item));

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _image,
    builder: (_, snapshot) {
      final data = snapshot.data;
      if (data == null) {
        return Image.asset('assets/image_rss.jpg', fit: BoxFit.cover, excludeFromSemantics: true);
      }
      return Image.memory(data, fit: BoxFit.cover, excludeFromSemantics: true);
    },
  );
}
