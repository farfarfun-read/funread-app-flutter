import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

class ArticlesScreen extends StatefulWidget {
  const ArticlesScreen({super.key, required this.channel});
  final MethodChannel channel;

  @override
  State<ArticlesScreen> createState() => _ArticlesScreenState();
}

class _ArticlesScreenState extends State<ArticlesScreen> {
  late final _channel = widget.channel;
  final _scroll = ScrollController();
  Completer<void>? _pending;
  Map? _config;
  List<Map> _rows = [];
  (int, String, String)? _query;
  bool _reading = false;
  bool _dirty = false;
  bool _loading = true;
  bool _more = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_bottom);
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'rows') {
        _readRows(call.arguments);
      } else if (call.method == 'state') {
        _apply(call.arguments);
      }
      _checkBottom();
    });
    _load();
  }

  Future<void> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (!mounted) return;
    final state = (await _channel.invokeMapMethod('ready'))!;
    if (!mounted) return;
    _config = config;
    _readRows(state);
    _apply(state);
    _checkBottom();
  }

  Future<void> _readRows(Map state) async {
    _query = (state['store'] as int, state['origin'] as String, state['sort'] as String);
    _dirty = true;
    if (_reading) return;
    _reading = true;
    try {
      while (mounted && _dirty) {
        _dirty = false;
        final rows = await compute(storedArticles, _query!);
        if (mounted && !_dirty) setState(() => _rows = rows);
      }
    } on FormatException catch (e) {
      if (mounted) _apply({'loading': false, 'more': false, 'error': e.message});
    } finally {
      _reading = false;
    }
    if (mounted) _checkBottom();
  }

  void _apply(Map state) {
    setState(() {
      _loading = state['loading'];
      _more = state['more'];
      _error = state['error'];
    });
    if (!_loading) {
      _pending?.complete();
      _pending = null;
    }
  }

  void _checkBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _bottom();
  });

  void _bottom() {
    if (_reading || !_scroll.hasClients || _scroll.position.extentAfter > 0 || _rows.isEmpty ||
        !_more || _loading || _error != null) {
      return;
    }
    _loadMore(false);
  }

  void _loadMore(bool force) {
    if (_loading) return;
    setState(() => _loading = true);
    unawaited(_request('more', force));
  }

  Future<void> _reload() {
    if (_pending != null) return _pending!.future;
    final pending = Completer<void>();
    _pending = pending;
    setState(() => _loading = true);
    unawaited(_request('refresh'));
    return pending.future;
  }

  Future<void> _request(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on PlatformException catch (error) {
      if (mounted) _apply({'loading': false, 'more': false, 'error': error.message ?? error.code});
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _pending?.complete();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _footerTap(BuildContext context) async {
    final labels = _config!['labels'];
    final error = _error;
    if (error != null) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(labels['error']),
          content: SingleChildScrollView(child: Text(error)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(labels['retry'])),
          ],
        ),
      );
      if (retry != true || !mounted || _error != error) return;
    }
    _loadMore(true);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final grid = config['style'] == 2;
    final count = grid ? (_rows.length + 1) ~/ 2 : _rows.length;
    Widget item(int index) => _Article(
      key: ValueKey((_rows[index]['origin'], _rows[index]['link'], _rows[index]['image'])),
      row: _rows[index], config: config, channel: _channel,
    );
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Stack(children: [
        RefreshIndicator(
          color: Color(config['accent']),
          onRefresh: _reload,
          child: ListView.builder(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: grid ? 8 / MediaQuery.devicePixelRatioOf(context) : 0)
                .copyWith(bottom: MediaQuery.paddingOf(context).bottom),
            itemCount: count + 1,
            itemBuilder: (context, index) {
              if (index == count) {
                return InkWell(
                  onTap: () => _footerTap(context),
                  child: SizedBox(height: 48, child: Center(
                    child: _loading
                        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_error == null ? config['labels']['end'] : config['failed'],
                            style: TextStyle(color: Color(config['secondary']))),
                  )),
                );
              }
              if (grid) {
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: item(2 * index)),
                  Expanded(child: 2 * index + 1 < _rows.length ? item(2 * index + 1) : const SizedBox.shrink()),
                ]);
              }
              return Column(children: [item(index), const ReaderDivider()]);
            },
          ),
        ),
        if (_loading && _rows.isEmpty && _pending == null)
          const Align(alignment: Alignment.topCenter, child: RefreshProgressIndicator()),
      ]),
    ));
  }
}

class _Article extends StatefulWidget {
  const _Article({super.key, required this.row, required this.config, required this.channel});
  final MethodChannel channel;
  final Map row;
  final Map config;

  @override
  State<_Article> createState() => _ArticleState();
}

class _ArticleState extends State<_Article> {
  Future<Uint8List?>? _image;
  int _width = 0;

  Widget _photo(int width, int height, bool grid) {
    if (_width != width) {
      _width = width;
      _image = widget.row['image'] == null ? null : widget.channel.invokeMethod<Uint8List>('image', {
        'origin': widget.row['origin'], 'link': widget.row['link'], 'image': widget.row['image'], 'width': width, 'height': height,
      });
    }
    return FutureBuilder<Uint8List?>(
      future: _image,
      builder: (_, snapshot) {
        final bytes = snapshot.data ?? (grid ? widget.config['placeholder'] : null);
        if (bytes == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(left: height == 68 ? 16 : 0),
          child: Image.memory(bytes, fit: BoxFit.cover, height: height.toDouble(), width: width.toDouble()),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final config = widget.config;
    final style = config['style'];
    final grid = style == 2;
    final compact = !grid && style != 1;
    final title = Text(row['title'], maxLines: 2, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: compact ? 16 : grid ? 13 : 15, color: Color(config[row['read'] ? 'read' : 'text'])));
    final date = Text(row['date'], maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: compact ? 12 : 11, color: Color(config['secondary'])));
    return InkWell(
      onTap: () => widget.channel.invokeMethod('read', {'origin': row['origin'], 'link': row['link'], 'title': row['title']}),
      child: compact
          ? SizedBox(height: 100, child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Align(alignment: Alignment.topLeft, child: title)), date,
              ])),
              _photo(94, 68, false),
            ])))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: grid ? const EdgeInsets.fromLTRB(4, 8, 4, 8) : const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LayoutBuilder(builder: (_, constraints) =>
                      _photo(constraints.maxWidth.ceil(), grid ? 272 : 208, grid)),
                  SizedBox(height: grid ? 10 : 12),
                  title,
                  SizedBox(height: grid ? 8 : 10),
                  date,
                ]),
              ),
              if (!grid) SizedBox(height: 8, child: ColoredBox(color: Color(config['divider']))),
            ]),
    );
  }
}

class RssScreen extends StatefulWidget {
  const RssScreen({super.key});

  @override
  State<RssScreen> createState() => _RssScreenState();
}

class _RssScreenState extends State<RssScreen> {
  static const channel = MethodChannel('funread/rssSort');
  late final _config = channel.invokeMapMethod('config');
  Map? _state;

  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'update') setState(() => _state = call.arguments);
    });
  }

  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(
    future: _config,
    builder: (context, result) {
      final config = result.data;
      if (config == null) return const SizedBox.shrink();
      final state = _state ?? config['state'] as Map;
      final tabs = List<String>.from(state['tabs'] ?? const []);
      return ReaderTheme(config: config, child: Scaffold(
        backgroundColor: Color(config['background']),
        appBar: AppBar(
          elevation: config['ink'] == true ? 0 : null,
          leading: BackButton(onPressed: () => channel.invokeMethod<void>('back')),
          title: Text(state['title'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: config['labels']['more'],
              onPressed: () => channel.invokeMethod<void>('more'),
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ),
        body: tabs.isEmpty ? const SizedBox.shrink() : _Categories(
          key: ValueKey(state['revision']), revision: state['revision'],
          index: state['index'], tabs: tabs, config: config,
        ),
      ));
    },
  );
}

class _Categories extends StatefulWidget {
  const _Categories({super.key, required this.revision, required this.index, required this.tabs, required this.config});
  final int revision;
  final int index;
  final List<String> tabs;
  final Map config;

  @override
  State<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<_Categories> with SingleTickerProviderStateMixin {
  late final _controller = TabController(
    length: widget.tabs.length, initialIndex: widget.index, vsync: this,
  );
  late int _requested = widget.index;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_select);
  }

  void _select() {
    if (_requested == _controller.index) return;
    _requested = _controller.index;
    _RssScreenState.channel.invokeMethod<void>('tab', {'revision': widget.revision, 'index': _requested});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final accent = Color(config['accent']);
    return Column(children: [
      if (widget.tabs.length > 1)
        TabBar(
          controller: _controller,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: accent,
          labelColor: config['ink'] == true ? Color(config['text']) : accent,
          unselectedLabelColor: Color(config['secondary']),
          tabs: [for (final name in widget.tabs) Tab(text: name)],
        ),
      Expanded(child: TabBarView(
        controller: _controller,
        children: [
          for (var i = 0; i < widget.tabs.length; i++)
            if ((widget.index - i).abs() <= 1)
              ArticlesScreen(key: ValueKey(i), channel: MethodChannel('funread/articles/${widget.revision}/$i'))
            else
              const SizedBox.shrink(),
        ],
      )),
    ]);
  }
}
