import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class FileActionsPanel extends StatefulWidget {
  const FileActionsPanel({super.key});

  @override
  State<FileActionsPanel> createState() => _FileActionsState();
}

class _FileActionsState extends State<FileActionsPanel> {
  static const _channel = MethodChannel('funread/fileActions');
  late var _config = _channel.invokeMapMethod('config');
  String _path = '';

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Material(child: Center(child: IconButton(icon: const Icon(Icons.refresh),
          tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
          onPressed: () => setState(() => _config = _channel.invokeMapMethod('config')))));
      }
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final items = List<String>.from(config['items']);
      final manual = config['manual'] == true;
      final accent = Color(config['accent']);
      final text = Color(config['text']);
      return ReaderTheme(config: config, child: Material(
        color: Color(config['card']),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Container(height: manual ? 52 : 55,
            alignment: AlignmentDirectional.centerStart,
            padding: EdgeInsets.fromLTRB(24, manual ? 12 : 10, 24, 0),
            child: Text(config['title'], maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: text, fontSize: 20, fontWeight: FontWeight.w500)))),
          if (manual) ...[
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(onChanged: (text) => _path = text, style: TextStyle(color: text, fontSize: 18),
                cursorColor: accent, decoration: InputDecoration(hintText: config['labels']['hint'],
                  isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 6),
                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)))))),
            Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: () => _channel.invokeMethod('cancel'),
                  child: Text((config['labels']['cancel'] as String).toUpperCase(), style: TextStyle(color: accent))),
                TextButton(onPressed: () => _channel.invokeMethod('confirm', _path),
                  child: Text((config['labels']['ok'] as String).toUpperCase(), style: TextStyle(color: accent))),
              ]),
            ),
          ] else Expanded(child: ListView.builder(itemCount: items.length, itemExtent: 48,
            padding: const EdgeInsets.only(bottom: 7),
            itemBuilder: (context, i) => InkWell(
              onTap: () => _channel.invokeMethod('select', i),
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 24),
                alignment: AlignmentDirectional.centerStart,
                child: Text(items[i], style: TextStyle(fontSize: 16, color: text),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
            ))),
        ]),
      ));
    },
  );
}

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key, this.picker = false});
  final bool picker;

  @override
  State<FileManagerScreen> createState() => _FileManagerState();
}

class _FileManagerState extends State<FileManagerScreen> {
  late final _channel = MethodChannel(widget.picker ? 'funread/filePicker' : 'funread/fileManager');
  int? _selected;
  final _search = TextEditingController();
  Map? _config;
  Map? _directory;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.picker) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'rows') _show(call.arguments);
      });
    }
    _action('load');
  }

  @override
  void dispose() {
    if (widget.picker) _channel.setMethodCallHandler(null);
    _search.dispose();
    super.dispose();
  }

  void _show(Map directory) {
    setState(() {
      _search.clear();
      _selected = null;
      _directory = directory;
      _error = null;
    });
  }

  Future<void> _action(String action, [int? index, String? name]) async {
    try {
      _config ??= (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      final directory = await _channel.invokeMapMethod(action, {
        'revision': _directory?['revision'], 'index': index,
        'name': ?name,
      });
      if (!mounted || directory == null) return;
      _show(directory);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _create() async {
    final config = _config!;
    final data = _directory;
    var name = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(config['labels']['create']),
        content: TextField(autofocus: true, onChanged: (value) => name = value,
          decoration: const InputDecoration(hintText: '文件夹名')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(config['labels']['cancel'])),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(config['labels']['ok'])),
        ],
      ),
    );
    if (mounted && confirmed == true && data == _directory) await _action('create', null, name);
  }

  Future<void> _menu(BuildContext row, int index) async {
    final directory = _directory;
    final box = row.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(row).context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
    final delete = await showMenu<bool>(
      context: row,
      position: RelativeRect.fromSize(anchor & Size(box.size.width, 0), overlay.size),
      items: [PopupMenuItem(value: true, child: Text(_config!['labels']['delete']))],
    );
    if (mounted && delete == true && directory == _directory) await _action('delete', index);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final data = _directory;
    if (_error != null || config == null || data == null) {
      return Scaffold(body: Center(child: _error == null ? const CircularProgressIndicator()
        : TextButton(onPressed: () => _action('load'), child: Text(_error!))));
    }
    final path = ['root', ...List<String>.from(data['path'])];
    final files = List<Map>.from(data['items']);
    final visible = files.asMap().keys.where((i) {
      final String name = files[i]['name'];
      return name == '..' || name.contains(_search.text);
    }).toList();
    final primary = Color(config['primary']);
    final fg = readerBrightness(primary) == Brightness.dark ? Colors.white : Colors.black87;
    final shade = readerBrightness(Color(config['background'])) == Brightness.dark
        ? const Color(0x10ffffff) : const Color(0x10000000);
    final text = Color(config['text']);
    final secondary = Color(config['secondary'] ?? config['text']);
    final style = TextStyle(color: widget.picker ? text : secondary, fontSize: 14, letterSpacing: 0);
    void back() {
      if (path.length == 1) {
        SystemNavigator.pop();
      } else {
        _action('path', path.length - 2);
      }
    }
    return PopScope(
      canPop: widget.picker || path.length == 1,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: ReaderTheme(config: config, child: Scaffold(
        backgroundColor: Color(config[widget.picker ? 'card' : 'background']),
        appBar: widget.picker ? AppBar(
          automaticallyImplyLeading: false, primary: false,
          title: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 20, letterSpacing: 0)),
          actions: [IconButton(tooltip: config['labels']['create'], onPressed: _create,
            icon: ImageIcon(MemoryImage(config['create']), color: fg))],
        ) : AppBar(
          leading: BackButton(onPressed: back), titleSpacing: 0,
          title: Padding(padding: const EdgeInsetsDirectional.only(start: 16, end: 24),
            child: Container(height: 30, padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
              decoration: BoxDecoration(color: shade, borderRadius: BorderRadius.circular(35),
                border: Border.all(color: shade, width: .5)),
              child: Row(children: [
                Expanded(child: TextField(
                  controller: _search, onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search, style: TextStyle(fontSize: 14, color: fg),
                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none,
                    hint: ReaderSearchHint(label: config['hint'], foreground: fg)),
                )),
                if (_search.text.isNotEmpty) ...[
                  IconButton(onPressed: () => setState(_search.clear), tooltip: config['labels']['clear'],
                    constraints: const BoxConstraints.tightFor(width: 32), padding: EdgeInsets.zero,
                    icon: Icon(Icons.close, color: fg, size: 18)),
                  IconButton(onPressed: () => FocusScope.of(context).unfocus(),
                    constraints: const BoxConstraints.tightFor(width: 32), padding: EdgeInsets.zero,
                    icon: Icon(Icons.arrow_forward, color: fg, size: 20)),
                ],
              ]))),
        ),
        primary: !widget.picker,
        body: SafeArea(top: false, bottom: !widget.picker, child: Column(children: [
          Material(elevation: 5, shadowColor: const Color(0x55000000), color: Color(config['card']), child: SizedBox(height: 24,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (var i = 0; i < path.length; i++)
                  InkWell(onTap: () => _action('path', i), child: Row(children: [
                    Text(path[i], style: style.copyWith(color: secondary)),
                    Image.asset('assets/file/arrow.png', width: 20, height: 24),
                  ])),
              ]))),
          Expanded(child: Scrollbar(child: ListView.separated(
            key: ValueKey(data['revision']), padding: EdgeInsets.zero, itemCount: visible.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final index = visible[i];
              final file = files[index];
              final up = file['icon'] == 'up';
              final enabled = file['enabled'] != false;
              final selected = _selected == index;
              return Builder(builder: (row) => Semantics(selected: widget.picker ? selected : null, child: InkWell(
                onTap: !enabled ? null : () {
                  if (widget.picker && file['icon'] == 'file') {
                    setState(() => _selected = index);
                  } else {
                    _action('open', index);
                  }
                },
                onLongPress: widget.picker ? null : up ? () {} : () => _menu(row, index),
                child: DecoratedBox(decoration: selected ? BoxDecoration(
                  borderRadius: BorderRadius.circular(1),
                  border: Border.all(color: text.withValues(alpha: text.a * secondary.a)),
                ) : const BoxDecoration(),
                child: Padding(padding: const EdgeInsets.all(5), child: Row(children: [
                  Image.asset('assets/file/${file['icon']}.png', width: 24, height: 24),
                  Expanded(child: Text(up ? '..' : file['name'], style: !enabled
                    ? style.copyWith(color: Color(config['disabled']))
                    : style)),
                ])),
              ))));
            },
          ))),
          if (widget.picker) Padding(padding: const EdgeInsets.all(3),
            child: Material(color: Color(config['accent']), child: InkWell(
              onTap: () => _action('confirm', _selected),
              child: Container(alignment: Alignment.center, padding: const EdgeInsets.all(10),
                child: Text(config['labels']['ok'], style: style.copyWith(
                  fontWeight: FontWeight.w500, height: 1.35,
                  color: readerBrightness(Color(config['accent'])) == Brightness.dark
                    ? Colors.white : Colors.black))),
            ))),
        ])),
      )),
    );
  }
}
