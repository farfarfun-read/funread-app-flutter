import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'reader_theme.dart';

class BookmarksScreen extends StatefulWidget {
  const BookmarksScreen({super.key, this.singleBook = false});
  final bool singleBook;

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  late final _channel = MethodChannel(widget.singleBook ? 'funread/chapterBookmarks' : 'funread/bookmarks');
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _items = [];
  Map<dynamic, dynamic>? _config;
  List<dynamic>? _groups;
  bool _failed = false;
  int _generation = 0;

  String label(String key) => _config!['labels'][key] as String;
  Color color(String key) => Color(_config![key] as int);

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'list') _showMarks(call.arguments);
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      _config ??= (await _channel.invokeMapMethod('config'))!;
      if (widget.singleBook) {
        final state = await _channel.invokeMapMethod('ready');
        if (mounted) _showMarks(state!);
        return;
      }
      final json = await _channel.invokeMethod<String>('all');
      final groups = await compute(bookmarkSections, json!);
      if (!mounted || _generation != generation) return;
      setState(() {
        _groups = groups;
        _failed = false;
      });
    } on Exception {
      if (mounted && _generation == generation) setState(() => _failed = true);
    }
  }

  void _showMarks(Map state) {
    final list = [for (final mark in state['items']) Map<String, dynamic>.from(mark)];
    setState(() {
      _items = list;
      _failed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _items != list) return;
      final scale = MediaQuery.textScalerOf(context);
      double offset = 0;
      for (final mark in list.take(state['start'])) {
        offset += 24 + 1 / MediaQuery.devicePixelRatioOf(context) + scale.scale(14) * 1.38;
        for (final field in ['bookText', 'content']) {
          if (mark[field] != '') offset += 8 + scale.scale(12) * 1.38;
        }
      }
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent).toDouble());
    });
  }

  Future<void> _export(bool markdown) async {
    try {
      final content = markdown
          ? await compute(bookmarkMarkdown, (await _channel.invokeMethod<String>('all'))!)
          : null;
      if (mounted) await _channel.invokeMethod<void>('export', content);
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _BookmarkDialog(
        item: item,
        label: label,
        write: (action, data) => _channel.invokeMethod<void>(action, data),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(body: Center(child: IconButton(
        icon: const Icon(Icons.refresh),
        tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
        onPressed: _load,
      )));
    }
    if (widget.singleBook && _config != null) {
      return ReaderTheme(config: _config!, child: Material(color: color('background'),
        child: SafeArea(top: false, child: ListView.builder(
          controller: _scroll, itemCount: _items.length,
          itemBuilder: (_, i) => Column(children: [
            _entry(_items[i]), const ReaderDivider(),
          ]),
        )),
      ));
    }
    if (_groups == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final background = color('background');
    return ReaderTheme(
      config: _config!,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          leading: const BackButton(onPressed: SystemNavigator.pop),
          title: Text(label('title')),
          actions: [
            SizedBox(width: 40, child: PopupMenuButton<bool>(
              onSelected: _export,
              itemBuilder: (_) => [
                PopupMenuItem(value: false, child: Text(label('export'))),
                PopupMenuItem(value: true, child: Text(label('markdown'))),
              ],
            )),
          ],
        ),
        body: SafeArea(top: false, child: CustomScrollView(
          slivers: [
            for (final section in _groups!)
              SliverMainAxisGroup(slivers: [
                PinnedHeaderSliver(child: Container(
                  color: background,
                  height: 32,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.only(left: 16),
                  child: Text(section['title'], maxLines: 1, overflow: TextOverflow.clip,
                      style: TextStyle(color: color('accent'), fontSize: 16)),
                )),
                SliverList.builder(
                  itemCount: section['entries'].length,
                  itemBuilder: (_, i) => _entry(section['entries'][i]),
                ),
              ]),
          ],
        )),
      ),
    );
  }

  Widget _entry(Map<String, dynamic> entry) {
    Widget line(String key, double size) => Padding(
      padding: const EdgeInsets.all(4),
      child: Text(entry[key], maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: size, color: color('secondary'), height: 1.38)),
    );
    return InkWell(
      onTap: widget.singleBook
          ? () => _channel.invokeMethod('open', entry['time']) : () => _edit(entry),
      onLongPress: widget.singleBook ? () => _edit(entry) : null,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          line('chapterName', 14),
          if (entry['bookText'] != '') line('bookText', 12),
          if (entry['content'] != '') line('content', 12),
        ]),
      ),
    );
  }
}

class BookmarkEditorPanel extends StatefulWidget {
  const BookmarkEditorPanel({super.key});

  @override
  State<BookmarkEditorPanel> createState() => _BookmarkEditorPanelState();
}

class _BookmarkEditorPanelState extends State<BookmarkEditorPanel> {
  static const _channel = MethodChannel('funread/bookmarkEditor');
  late Future<Map<String, dynamic>?> _config;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _config = _channel.invokeMapMethod<String, dynamic>('config').whenComplete(binding.allowFirstFrame);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, result) {
      if (result.hasError) {
        return Center(child: Material(child: TextButton(
          onPressed: () => setState(() => _config = _channel.invokeMapMethod('config')),
          child: Text(result.error.toString()),
        )));
      }
      final config = result.data;
      if (config == null) return const SizedBox.shrink();
      return ReaderTheme(config: config, child: _BookmarkDialog(
        item: config, label: (key) => config['labels'][key], embedded: true,
        write: (action, data) => _channel.invokeMethod<void>(action, data),
      ));
    },
  );
}

class _BookmarkDialog extends StatefulWidget {
  const _BookmarkDialog({required this.item, required this.label, required this.write, this.embedded = false});

  final Map<String, dynamic> item;
  final bool embedded;
  final String Function(String) label;
  final Future<void> Function(String, Map<String, dynamic>) write;

  @override
  State<_BookmarkDialog> createState() => _BookmarkDialogState();
}

class _BookmarkDialogState extends State<_BookmarkDialog> {
  late String _text = widget.item['bookText'];
  late String _note = widget.item['content'];
  bool _saving = false;
  String? _error;

  Future<void> _submit(String action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.write(action, {
        'time': widget.item['time'],
        'bookText': _text,
        'content': _note,
      });
      if (mounted && !widget.embedded) Navigator.pop(context);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message ?? e.code;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    void cancel() {
      if (_saving) return;
      if (widget.embedded) {
        _submit('cancel');
      } else {
        Navigator.pop(context);
      }
    }
    final dialog = Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppBar(title: Text(label('bookmark')), primary: false, automaticallyImplyLeading: false),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Align(
          alignment: AlignmentDirectional.centerStart, child: Text(widget.item['chapterName']))),
        Flexible(child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
              initialValue: _text, maxLines: null,
              decoration: InputDecoration(labelText: label('content')),
              onChanged: (value) => _text = value,
            ),
            TextFormField(
              initialValue: _note, maxLines: null,
              decoration: InputDecoration(labelText: label('note')),
              onChanged: (value) => _note = value,
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        )),
        Row(children: [
          if (widget.item['canDelete'] != false)
            TextButton(onPressed: _saving ? null : () => _submit('delete'), child: Text(label('delete'))),
          const Spacer(),
          TextButton(onPressed: _saving ? null : cancel, child: Text(label('cancel'))),
          TextButton(onPressed: _saving ? null : () => _submit('save'), child: Text(label('ok'))),
        ]),
      ]),
    );
    if (!widget.embedded) return dialog;
    return Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: cancel)),
      dialog,
    ]);
  }
}
