import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

class BookmarksScreen extends StatefulWidget {
  const BookmarksScreen({super.key});

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  static const _channel = MethodChannel('funread/bookmarks');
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
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      _config ??= (await _channel.invokeMapMethod('config'))!;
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
    if (_groups == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final background = color('background');
    final primary = color('primary');
    return Theme(
      data: ThemeData(
        brightness: ThemeData.estimateBrightnessForColor(background),
        primaryColor: primary,
        useMaterial3: false,
      ),
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          leading: const BackButton(onPressed: SystemNavigator.pop),
          title: Text(label('title')),
          toolbarHeight: kToolbarHeight,
          shadowColor: const Color(0x55000000),
          elevation: (_config!['elevation'] as num?)?.toDouble(),
          backgroundColor: primary,
          foregroundColor: ThemeData.estimateBrightnessForColor(primary) == Brightness.dark
              ? Colors.white : Colors.black87,
          actions: [
            PopupMenuButton<bool>(
              onSelected: _export,
              itemBuilder: (_) => [
                PopupMenuItem(value: false, child: Text(label('export'))),
                PopupMenuItem(value: true, child: Text(label('markdown'))),
              ],
            ),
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
      onTap: () => _edit(entry),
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

class _BookmarkDialog extends StatefulWidget {
  const _BookmarkDialog({required this.item, required this.label, required this.write});

  final Map<String, dynamic> item;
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
      if (mounted) Navigator.pop(context);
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
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppBar(title: Text(label('bookmark')), automaticallyImplyLeading: false),
        Flexible(child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.item['chapterName']),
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
          TextButton(onPressed: _saving ? null : () => _submit('delete'), child: Text(label('delete'))),
          const Spacer(),
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(label('cancel'))),
          TextButton(onPressed: _saving ? null : () => _submit('save'), child: Text(label('ok'))),
        ]),
      ]),
    );
  }
}
