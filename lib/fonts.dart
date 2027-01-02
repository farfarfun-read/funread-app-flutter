import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_labels.dart';
import 'file_manager.dart';
import 'font_files.dart';
import 'reader_theme.dart';

class FontsPanel extends StatefulWidget {
  const FontsPanel({super.key});

  @override
  State<FontsPanel> createState() => _FontsState();
}

class _FontsState extends State<FontsPanel> {
  static const _channel = MethodChannel('funread/fonts');
  final _config = _channel.invokeMapMethod('config');
  Map? _rows;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') setState(() => _rows = call.arguments);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _system(Map config) async {
    final families = config['families'] as List;
    final selected = await _channel.invokeMethod<int>(
      'pickOption', {'title': config['labels']['system'], 'items': families});
    if (selected != null && mounted) await _channel.invokeMethod('system', selected);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final rows = _rows ?? config;
      Map args(int index) => {'index': index, 'revision': rows['revision']};
      return _fontList(config, rows['names'], rows['current'],
        system: () => _system(config), folder: () => _channel.invokeMethod('folder'),
        select: (i) => _channel.invokeMethod('select', args(i)),
        preview: (index, fallback) => LayoutBuilder(builder: (context, constraints) {
          final ratio = MediaQuery.devicePixelRatioOf(context);
          final width = (constraints.maxWidth * ratio).floor();
          return FutureBuilder<Uint8List?>(
            key: ValueKey((rows['revision'], index, width)),
            future: _channel.invokeMethod<Uint8List>('preview', {...args(index), 'width': width}),
            builder: (_, image) => image.hasData ? Image.memory(image.data!, scale: ratio) : fallback,
          );
        }),
      );
    },
  );
}

Widget _fontList(Map config, List names, String? current, {
  required VoidCallback system, required VoidCallback folder, required ValueChanged<int> select,
  required Widget Function(int, Text) preview, String? error,
}) {
  final labels = config['labels'];
  final text = Color(config['text']);
  final light = readerBrightness(Color(config['primary'])) == Brightness.light;
  return ReaderTheme(config: config, child: Material(color: Color(config['background']), child: Column(children: [
    ReaderListBar(config: config, action: labels['default'], onAction: system,
      trailing: PopupMenuButton<String>(
        iconColor: light ? Colors.black87 : Colors.white,
        itemBuilder: (_) => [PopupMenuItem(value: 'folder', child: Text(labels['folder']))],
        onSelected: (_) => folder(),
      )),
    if (error != null) TextButton(onPressed: folder, child: Text(error)),
    Expanded(child: Scrollbar(interactive: true, child: ListView.builder(
      padding: EdgeInsets.zero, itemCount: names.length,
      itemBuilder: (context, index) {
        final name = names[index] as String;
        final selected = name == current;
        return Semantics(selected: selected, label: name, child: InkWell(
          onTap: () => select(index),
          child: ExcludeSemantics(child: Padding(padding: const EdgeInsets.all(5), child: Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.all(5),
              child: preview(index, Text(name, style: TextStyle(color: text, fontSize: 14, letterSpacing: 0))))),
            SizedBox.square(dimension: 24, child: !selected ? null : config['check'] == null ?
                Icon(Icons.check, color: text) : ImageIcon(MemoryImage(config['check']), color: text)),
          ]))),
        ));
      },
    ))),
  ])));
}

class ReaderFonts extends StatefulWidget {
  const ReaderFonts({super.key, required this.colors, required this.root, this.current});
  final Map colors;
  final String root;
  final String? current;

  @override
  State<ReaderFonts> createState() => _ReaderFontsState();
}

class _ReaderFontsState extends State<ReaderFonts> {
  late final _saved = File('${widget.root}/font-folder');
  List<MapEntry<String, Uri>> _fonts = [];
  final _previews = <Uri, Future<String?>>{};
  Future<void> _pending = Future.value();
  int _revision = 0;
  String? _error;
  Map get _colors => {...widget.colors, 'background': widget.colors['dialog'] ?? widget.colors['background']};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  Future<void> _start() async {
    try {
      if (await _saved.exists()) {
        final path = Uri.parse(await _saved.readAsString());
        if (mounted) await _load(path);
        return;
      }
    } on Exception {
      // Android can revoke access to a previously selected folder.
    }
    if (mounted) await _folder();
  }

  Future<void> _load(Uri folder, {bool remember = false}) async {
    final id = ++_revision;
    final storage = await getExternalStorageDirectory();
    final files = await fontFiles(folder, storage == null ? null : Directory('${storage.path}/font'),
        persist: remember && folder.scheme == 'content');
    if (!mounted || id != _revision) return;
    if (remember) await _saved.writeAsString(folder.toString(), flush: true);
    if (!mounted || id != _revision) return;
    setState(() {
      _fonts = files.entries.toList();
      _previews.clear();
      _error = null;
    });
  }

  Future<void> _folder() async {
    try {
      final title = context.label('select_folder', '选择文件夹');
      final manual = context.label('manual_input', '手动输入');
      final mode = await fileActions(context, _colors, title, [
        context.label('sys_folder_picker', '系统文件夹选择器'), context.label('app_folder_picker', '自带文件夹选择器'),
        manual, 'SD/Fonts',
      ], picker: true);
      if (!mounted || mode == null) return;
      final Uri folder;
      if (mode == 0) {
        final selected = await FlutterFileDialog.pickDirectory();
        if (selected == null) return;
        folder = Uri.parse(selected.toString());
      } else if (mode == 1) {
        final dir = await pickAppPath(context, _colors);
        if (dir == null) return;
        folder = dir.uri;
      } else {
        final path = mode == 3 ? '/storage/emulated/0/Fonts' :
            await fileActions(context, _colors, manual, [], hint: '/storage/emulated/0/Fonts') as String?;
        if (path == null) return;
        final directory = Directory(path.trim());
        if (!directory.isAbsolute) throw const FormatException('请输入文件夹的完整路径');
        final resolved = await directory.resolveSymbolicLinks();
        if (!resolved.startsWith('/storage/')) throw const FormatException('请选择共享存储文件夹');
        folder = Directory(resolved).uri;
      }
      if (mounted) await _load(folder, remember: true);
    } catch (_) {
      if (mounted) setState(() => _error = '读取字体文件夹失败，点此重新选择');
    }
  }

  Future<void> _system() async {
    final choice = await fileActions(context, _colors, context.label('system_typeface', '系统内置字体样式'),
        const ['系统默认字体', '系统衬线字体', '系统等宽字体']);
    if (choice is int && mounted) Navigator.pop(context, choice);
  }

  Future<void> _select(int index) async {
    final row = _fonts[index];
    try {
      final file = await fontFile(row.key, row.value);
      if (await file.length() > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
      final bytes = await file.readAsBytes();
      checkFont(bytes);
      if (mounted && _fonts.contains(row) && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, XFile.fromData(bytes, path: row.key));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error is FormatException ? error.message : '无法加载字体，请重新选择');
    }
  }

  Future<String?> _preview(MapEntry<String, Uri> row) {
    final revision = _revision;
    final preview = _pending.then<String?>((_) async {
      if (!mounted || revision != _revision) return null;
      return fontPreview(row.key, row.value);
    });
    _pending = preview.then<void>((_) {}, onError: (Object _) {});
    return preview;
  }

  @override
  Widget build(BuildContext context) => _fontList({
    ..._colors,
    'labels': {'title': context.label('select_font', '选择字体'), 'default': context.label('default_font', '默认字体'),
      'folder': context.label('other_folder', '其它目录')},
  }, _fonts.map((e) => e.key).toList(), widget.current, error: _error,
      system: _system, folder: _folder, select: _select, preview: (i, label) {
        final row = _fonts[i];
        return FutureBuilder<String?>(
          key: ValueKey((_revision, row.value)),
          future: _previews.putIfAbsent(row.value, () => _preview(row)),
          builder: (context, value) => value.hasData ?
              Text(row.key, style: label.style!.copyWith(fontFamily: value.data)) : label,
        );
      });
}
