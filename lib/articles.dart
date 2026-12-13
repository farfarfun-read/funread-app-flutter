import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/articles');

class ArticlesScreen extends StatefulWidget {
  const ArticlesScreen({super.key});

  @override
  State<ArticlesScreen> createState() => _ArticlesScreenState();
}

class _ArticlesScreenState extends State<ArticlesScreen> {
  final _scroll = ScrollController();
  Completer<void>? _pending;
  Map? _config;
  List _rows = [];
  bool _loading = true;
  bool _more = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_bottom);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') {
        setState(() => _rows = call.arguments);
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
    _rows = state['rows'];
    _apply(state);
    _checkBottom();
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
    if (!_scroll.hasClients || _scroll.position.extentAfter > 0 || _rows.isEmpty ||
        !_more || _loading || _error != null) {
      return;
    }
    _loadMore(false);
  }

  void _loadMore(bool force) {
    if (_loading) return;
    setState(() => _loading = true);
    _channel.invokeMethod('more', force);
  }

  Future<void> _reload() {
    final pending = _pending ??= Completer<void>();
    _channel.invokeMethod('refresh');
    return pending.future;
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
    if (_error != null) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(labels['error']),
          content: SingleChildScrollView(child: Text(_error!)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(labels['retry'])),
          ],
        ),
      );
      if (retry != true || !mounted) return;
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
      key: ValueKey((_rows[index]['link'], _rows[index]['image'])), row: _rows[index], config: config,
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
  const _Article({super.key, required this.row, required this.config});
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
      _image = widget.row['image'] == null ? null : _channel.invokeMethod<Uint8List>('image', {
        'link': widget.row['link'], 'width': width, 'height': height,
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
      onTap: () => _channel.invokeMethod('read', {'link': row['link']}),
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
