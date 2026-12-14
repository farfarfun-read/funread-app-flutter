import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});

  @override
  State<FileManagerScreen> createState() => _FileManagerState();
}

class _FileManagerState extends State<FileManagerScreen> {
  static const _channel = MethodChannel('funread/fileManager');
  final _search = TextEditingController();
  Map? _config;
  Map? _directory;
  String? _error;

  @override
  void initState() {
    super.initState();
    _action('load');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _action(String action, [int? index]) async {
    try {
      _config ??= (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      final directory = await _channel.invokeMapMethod(action, {
        'revision': _directory?['revision'], 'index': index,
      });
      if (!mounted || directory == null) return;
      setState(() {
        _search.clear();
        _directory = directory;
        _error = null;
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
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
    final fg = ThemeData.estimateBrightnessForColor(primary) == Brightness.dark ? Colors.white : Colors.black87;
    final style = TextStyle(color: Color(config['text']), fontSize: 14);
    void back() {
      if (path.length == 1) {
        SystemNavigator.pop();
      } else {
        _action('path', path.length - 2);
      }
    }
    return PopScope(
      canPop: path.length == 1,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: ReaderTheme(config: config, child: Scaffold(
        backgroundColor: Color(config['background']),
        appBar: AppBar(
          leading: BackButton(onPressed: back), titleSpacing: 0,
          title: Padding(padding: const EdgeInsetsDirectional.only(end: 24),
            child: Container(height: 30, padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: fg.withValues(alpha: .07), borderRadius: BorderRadius.circular(35)),
              child: Row(children: [
                Expanded(child: TextField(
                  controller: _search, onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search, style: TextStyle(fontSize: 14, color: fg),
                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none,
                    hintText: config['hint'], hintStyle: TextStyle(color: fg.withValues(alpha: .65))),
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
        body: SafeArea(top: false, child: Column(children: [
          Material(elevation: 5, color: Color(config['card']), child: SizedBox(height: 24,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (var i = 0; i < path.length; i++)
                  InkWell(onTap: () => _action('path', i), child: Row(children: [
                    Text(path[i], style: style),
                    Image.memory(config['arrow'], width: 20, height: 24),
                  ])),
              ]))),
          Expanded(child: Scrollbar(child: ListView.separated(
            key: ValueKey(data['revision']), padding: EdgeInsets.zero, itemCount: visible.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final index = visible[i];
              final file = files[index];
              final up = file['icon'] == 'up';
              return Builder(builder: (row) => InkWell(
                onTap: () => _action('open', index),
                onLongPress: up ? () {} : () => _menu(row, index),
                child: Padding(padding: const EdgeInsets.all(5), child: Row(children: [
                  Image.memory(config[file['icon']], width: 24, height: 24),
                  Expanded(child: Text(up ? '..' : file['name'], style: style)),
                ])),
              ));
            },
          ))),
        ])),
      )),
    );
  }
}
