import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:path_provider/path_provider.dart';

import 'app_labels.dart';
import 'private_files.dart';
import 'reader_theme.dart';

List<String> filePickerOptions(BuildContext context) => [
  context.label('sys_file_picker', '系统文件选择器'),
  context.label('app_file_picker', '自带文件选择器'),
];

Future<XFile?> pickLocalFile(BuildContext context, Map colors, List<String> extensions, {required bool system}) async {
  if (system) return openFile(acceptedTypeGroups: [XTypeGroup(extensions: extensions)]);
  final file = await pickAppPath(context, colors, extensions: extensions);
  return file == null ? null : XFile(file.path);
}

Future<XFile?> pickJsonFile(BuildContext context, Map colors) async {
  const extensions = ['txt', 'json', 'zip'];
  final choice = await fileActions(context, colors, context.label('select_file', '选择文件'),
      filePickerOptions(context), picker: true);
  if (choice == null || !context.mounted) return null;
  if (choice == 0) {
    try {
      return await openFile(acceptedTypeGroups: [
        const XTypeGroup(extensions: extensions, mimeTypes: ['text/*']),
      ]);
    } on PlatformException catch (error) {
      // Only a missing Android document picker falls back to the app picker.
      if (error.code != 'ActivityNotFoundException') rethrow;
      if (!context.mounted) return null;
    }
  }
  return pickLocalFile(context, colors, extensions, system: false);
}

// The editor inserts a reference. Do not turn a document URI into a temporary copy.
Future<String?> pickFileReference(BuildContext context, Map colors) async {
  final choice = await fileActions(context, colors, context.label('select_file', '选择文件'),
      filePickerOptions(context), picker: true);
  if (choice == null || !context.mounted) return null;
  if (choice == 0) {
    final result = await FlutterFileDialog.pickFile(params: const OpenFileDialogParams(copyFileToCacheDir: false));
    if (result == null) return null;
    final uri = Uri.parse(result);
    if (uri.scheme == 'content' && uri.hasAuthority) return result;
    if (uri.scheme == 'file' || uri.scheme.isEmpty && result.startsWith('/')) return uri.toFilePath();
    throw const FormatException('文件地址无效');
  }
  return (await pickAppPath(context, colors, extensions: const []))?.path;
}

Future<XFile?> pickArtwork(BuildContext context, Map colors) async {
  final choice = await fileActions(context, colors, context.label('select_image', '选择图片'), [
    context.label('sys_image_picker', '系统图片选择器'), ...filePickerOptions(context),
  ], picker: true);
  if (choice == null || !context.mounted) return null;
  if (choice == 0) return ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
  return pickLocalFile(context, colors, const ['jpg', 'jpeg', 'webp', 'png'], system: choice == 1);
}

typedef SaveDocument = Future<String> Function(String name, Uint8List bytes, String mime);

Future<Uri> writeNewFile(Directory folder, String name, Uint8List bytes) async {
  if (!folder.isAbsolute || name.isEmpty || name == '.' || name == '..' || name.contains(RegExp(r'[/\\\x00-\x1f]')) ||
      Directory(await folder.resolveSymbolicLinks()).uri != folder.uri) {
    throw const FileSystemException('文件名或保存目录无效');
  }
  final target = File.fromUri(folder.uri.resolve(Uri.encodeComponent(name)));
  await target.create(exclusive: true);
  try {
    await target.writeAsBytes(bytes, flush: true);
    return target.uri;
  } catch (_) {
    if (await target.exists()) await target.delete();
    rethrow;
  }
}

Map exportColors(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return context.findAncestorWidgetOfExactType<ReaderTheme>()?.config ?? {
    'primary': colors.primary.toARGB32(), 'accent': colors.primary.toARGB32(),
    'background': colors.surface.toARGB32(), 'text': colors.onSurface.toARGB32(),
  };
}

Future<(Uri, DirectoryLocation?)?> pickExportDirectory(BuildContext context, Map colors, {
  String? title, Uri? previous, Future<void> Function()? pickFiles, Future<void> Function()? upload,
}) async {
  final manual = context.label('manual_input', '手动输入');
  final choice = await fileActions(context, colors, title ?? context.label('select_folder', '选择文件夹'), [
    if (upload != null) context.label('upload_url', '上传 URL'),
    context.label('sys_folder_picker', '系统文件夹选择器'), context.label('app_folder_picker', '自带文件夹选择器'), manual,
    if (previous != null) previous.scheme == 'file' ? previous.toFilePath() : previous.toString(),
    if (pickFiles != null) context.label('sys_file_picker', '系统文件选择器'),
  ], picker: true);
  if (!context.mounted || choice is! int) return null;
  if (upload != null && choice == 0) {
    await upload();
    return null;
  }
  final mode = upload == null ? choice : choice - 1;
  if (mode == 3 && previous != null) return (previous, null);
  if (mode == (previous == null ? 3 : 4) && pickFiles != null) {
    await pickFiles();
    return null;
  }
  if (mode == 0) {
    final directory = await FlutterFileDialog.pickDirectory();
    if (directory == null) return null;
    return (Uri.parse(directory.toString()), directory);
  }
  final Directory folder;
  if (mode == 1) {
    final path = await pickAppPath(context, colors);
    if (path == null) return null;
    folder = Directory(path.path);
  } else {
    final path = await fileActions(context, colors, manual, [], hint: '/storage/emulated/0/Download') as String?;
    if (path == null) return null;
    final selected = Directory(path.trim());
    if (!selected.isAbsolute) throw const FormatException('请输入文件夹的完整路径');
    folder = Directory(await selected.resolveSymbolicLinks());
  }
  return (folder.uri, null);
}

Future<SaveDocument?> pickExportFolder(BuildContext context, Map colors, {
  String? title, Future<void> Function()? upload,
}) async {
  final selection = await pickExportDirectory(context, colors, title: title, upload: upload);
  if (selection == null) return null;
  final (uri, directory) = selection;
  return (name, bytes, mime) async {
    if (directory == null) {
      return (await writeNewFile(Directory.fromUri(uri), name, bytes)).toString();
    }
    final path = await FlutterFileDialog.saveFileToDirectory(
      directory: directory, data: bytes, fileName: name, mimeType: mime,
    );
    if (path == null || path.isEmpty) throw const FileSystemException('保存失败，请检查目录和文件名');
    // Android's file dialog returns Uri.getPath(), with both document IDs
    // decoded. Restore the provider and encode the complete child ID as one segment.
    if (uri.scheme == 'content' && uri.pathSegments.length == 2 && uri.pathSegments.first == 'tree') {
      final prefix = '/tree/${uri.pathSegments.last}/document/';
      if (path.startsWith(prefix) && path.length > prefix.length) {
        return '$uri/document/${Uri.encodeComponent(path.substring(prefix.length))}';
      }
    }
    return path;
  };
}

// HandleFileActivity adds the day/night transparent50 resource below its alert.
Color _pickerShade(BuildContext context) => Color.alphaBlend(const Color(0x99000000),
    Theme.of(context).brightness == Brightness.dark ? const Color(0x50ffffff) : const Color(0x50000000));

Future<Object?> fileActions(BuildContext context, Map colors, String title, List<String> items,
    {String? hint, bool picker = false}) =>
    readerDialog<Object>(
      context: context,
      barrierColor: picker || hint != null ? _pickerShade(context) : const Color(0x99000000),
      builder: (dialog) => Dialog(
        insetPadding: const EdgeInsets.symmetric(vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 560, height: hint == null ? 64 + 48.0 * items.length : 164,
          child: FileActionsPanel(
            config: {
              ...colors, 'title': title, 'items': items, 'manual': hint != null,
              'card': colors['dialog'] ?? colors['background'],
              'labels': {'hint': hint, 'cancel': context.label('dialog_cancel', '取消'), 'ok': context.label('dialog_confirm', '确定')},
            },
            onResult: (choice) => Navigator.pop(dialog, choice),
          )),
      ),
    );

Future<FileSystemEntity?> pickAppPath(BuildContext context, Map colors, {List<String>? extensions}) async {
  final storage = await getExternalStorageDirectory();
  if (storage == null) throw const FileSystemException('应用专属目录不可用');
  final root = Directory(await storage.resolveSymbolicLinks());
  if (!context.mounted) return null;
  final files = PrivateFiles(root, (_) async {}, (_) async => false);
  final title = extensions == null ? context.label('select_folder', '选择文件夹') : context.label('select_file', '选择文件');
  List<Map> entries = [];
  return readerDialog<FileSystemEntity>(
    context: context, barrierColor: _pickerShade(context),
    builder: (dialog) => Dialog(
      insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(),
      child: FileManagerScreen(picker: true, config: {
        ...colors, 'card': colors['dialog'] ?? colors['background'], 'title': title, 'disabled': 0xff949494,
        'labels': {'create': '新建文件夹', 'cancel': context.label('dialog_cancel', '取消'), 'ok': context.label('dialog_confirm', '确定')},
      }, action: (action, args) async {
        if (action == 'confirm') {
          final dir = await files.currentDirectory(args['revision']);
          FileSystemEntity selected = dir;
          if (extensions != null) {
            final int? i = args['index'];
            if (i == null || entries[i]['enabled'] != true) throw const FormatException('请选择文件');
            final file = File('${dir.path}/${entries[i]['name']}');
            if (await file.resolveSymbolicLinks() != file.path || !await file.exists()) {
              throw const FileSystemException('文件已变化');
            }
            selected = file;
          }
          if (dialog.mounted) Navigator.pop(dialog, selected);
          return null;
        }
        final data = await files.action(action, args);
        if (data == null) return null;
        entries = [for (final entry in data['items']) <String, dynamic>{...entry}];
        data['items'] = entries;
        for (final entry in entries) {
          if (entry['icon'] == 'file') {
            entry['enabled'] = extensions != null && (extensions.isEmpty || entry['name'].contains('.') &&
                extensions.contains(entry['name'].split('.').last.toLowerCase()));
          }
        }
        return data;
      }),
    ),
  );
}

class FileActionsPanel extends StatefulWidget {
  const FileActionsPanel({super.key, required this.config, required this.onResult});
  final Map config;
  final ValueChanged<Object?> onResult;

  @override
  State<FileActionsPanel> createState() => _FileActionsState();
}

class _FileActionsState extends State<FileActionsPanel> {
  String _path = '';

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final items = List<String>.from(config['items']);
    final manual = config['manual'] == true;
    final accent = Color(config['accent']);
    final text = Color(config['text']);
    return ReaderTheme(
      config: config,
      child: Material(
        color: Color(config['card']),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Container(
                height: manual ? 52 : 55,
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Text(
                  config['title'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: text, fontSize: 20, fontWeight: FontWeight.w500),
                ),
              ),
            ),
            if (manual) ...[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextField(
                    onChanged: (text) => _path = text,
                    style: TextStyle(color: text, fontSize: 18),
                    cursorColor: accent,
                    decoration: InputDecoration(
                      hintText: config['labels']['hint'],
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
                      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => widget.onResult(null),
                      child: Text(
                        (config['labels']['cancel'] as String).toUpperCase(),
                        style: TextStyle(color: accent),
                      ),
                    ),
                    TextButton(
                      onPressed: () => widget.onResult(_path),
                      child: Text(
                        (config['labels']['ok'] as String).toUpperCase(),
                        style: TextStyle(color: accent),
                      ),
                    ),
                  ],
                ),
              ),
            ] else
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemExtent: 48,
                  padding: const EdgeInsets.only(bottom: 9),
                  itemBuilder: (context, i) => InkWell(
                    onTap: () => widget.onResult(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        items[i],
                        style: TextStyle(fontSize: 16, color: text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({
    super.key,
    this.picker = false,
    required this.config,
    required this.action,
    this.updates,
  });
  final Map config;
  final Future<Map?> Function(String action, Map args) action;
  final Stream<Map>? updates;
  final bool picker;

  @override
  State<FileManagerScreen> createState() => _FileManagerState();
}

class _FileManagerState extends State<FileManagerScreen> {
  StreamSubscription<Map>? _updates;
  bool _busy = false;
  int? _selected;
  final _search = TextEditingController();
  Map get _config => widget.config;
  Map? _directory;
  String? _error;

  @override
  void initState() {
    super.initState();
    _updates = widget.updates?.listen(_show);
    _action('load');
  }

  @override
  void dispose() {
    _updates?.cancel();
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
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = await widget.action(action, {
        'revision': _directory?['revision'],
        'index': index,
        'name': ?name,
      });
      if (mounted && data != null) _show(data);
    } catch (error) {
      if (!mounted) return;
      if (_directory == null) {
        setState(() => _error = '$error');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final config = _config;
    final data = _directory;
    var name = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(config['labels']['create']),
        content: TextField(
          autofocus: true,
          onChanged: (value) => name = value,
          decoration: const InputDecoration(hintText: '文件夹名'),
        ),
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
      items: [PopupMenuItem(value: true, child: Text(_config['labels']['delete']))],
    );
    if (mounted && delete == true && directory == _directory) await _action('delete', index);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final data = _directory;
    if (_error != null || data == null) {
      return Scaffold(
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : TextButton(onPressed: () => _action('load'), child: Text(_error!)),
        ),
      );
    }
    final path = ['root', ...List<String>.from(data['path'])];
    final files = List<Map>.from(data['items']);
    final visible = files.asMap().keys.where((i) {
      final String name = files[i]['name'];
      return name == '..' || name.contains(_search.text);
    }).toList();
    final primary = Color(config['primary']);
    final fg = readerBrightness(primary) == Brightness.dark ? Colors.white : Colors.black87;
    final dark = readerBrightness(Color(config['background'])) == Brightness.dark;
    final shade = dark ? const Color(0x10ffffff) : const Color(0x10000000);
    final text = Color(config['text']);
    final secondary = Color(config['secondary'] ?? config['text']);
    final style = TextStyle(color: widget.picker ? text : secondary, fontSize: 14, letterSpacing: 0);
    void back() {
      if (path.length == 1) {
        Navigator.maybePop(context);
      } else {
        _action('path', path.length - 2);
      }
    }

    return PopScope(
      canPop: !_busy && (widget.picker || path.length == 1),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) back();
      },
      child: ReaderTheme(
        config: config,
        child: Scaffold(
          backgroundColor: Color(config[widget.picker ? 'card' : 'background']),
          appBar: widget.picker
              ? AppBar(
                  automaticallyImplyLeading: false,
                  primary: false,
                  title: Text(
                    config['title'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 20, letterSpacing: 0),
                  ),
                  actions: [
                    IconButton(
                      tooltip: config['labels']['create'],
                      onPressed: _create,
                      icon: Icon(Icons.create_new_folder_outlined, color: fg),
                    ),
                  ],
                )
              : AppBar(
                  elevation: 0,
                  leading: BackButton(onPressed: _busy ? null : back, color: fg.withValues(alpha: .7)),
                  titleSpacing: 0,
                  actions: [
                    if (config['upload'] == true)
                      IconButton(
                        tooltip: '上传新文件',
                        icon: const Icon(Icons.file_upload_outlined),
                        onPressed: _busy ? null : () => _action('upload'),
                      ),
                    if (config['create'] == true)
                      IconButton(
                        tooltip: config['labels']['create'],
                        onPressed: _busy ? null : _create,
                        icon: const Icon(Icons.create_new_folder_outlined),
                      ),
                  ],
                  title: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 16, end: 24),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
                      decoration: BoxDecoration(
                        color: shade,
                        borderRadius: BorderRadius.circular(35),
                        border: Border.all(color: shade, width: .5),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              textInputAction: TextInputAction.search,
                              style: TextStyle(fontSize: 14, color: fg),
                              decoration: InputDecoration(
                                isCollapsed: true,
                                border: InputBorder.none,
                                hint: ReaderSearchHint(label: config['hint'], foreground: fg),
                              ),
                            ),
                          ),
                          if (_search.text.isNotEmpty) ...[
                            IconButton(
                              onPressed: () => setState(_search.clear),
                              tooltip: config['labels']['clear'],
                              constraints: const BoxConstraints.tightFor(width: 32),
                              padding: EdgeInsets.zero,
                              icon: Icon(Icons.close, color: fg, size: 18),
                            ),
                            IconButton(
                              onPressed: () => FocusScope.of(context).unfocus(),
                              constraints: const BoxConstraints.tightFor(width: 32),
                              padding: EdgeInsets.zero,
                              icon: Icon(Icons.arrow_forward, color: fg, size: 20),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
          primary: !widget.picker,
          body: SafeArea(
            top: false,
            bottom: !widget.picker,
            child: Column(
              children: [
                if (_busy) const LinearProgressIndicator(),
                Material(
                  elevation: 5,
                  shadowColor: const Color(0x55000000),
                  color: widget.picker ? Color(config['card']) : Color(dark ? 0xff1c2233 : 0xffffffff),
                  child: SizedBox(
                    height: 24,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        for (var i = 0; i < path.length; i++)
                          InkWell(
                            onTap: () => _action('path', i),
                            child: Row(
                              children: [
                                Text(path[i], style: style.copyWith(color: secondary)),
                                Image.asset('assets/file/arrow.png', width: 20, height: 24),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Scrollbar(
                    child: ListView.separated(
                      key: ValueKey(data['revision']),
                      padding: EdgeInsets.zero,
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final index = visible[i];
                        final file = files[index];
                        final up = file['icon'] == 'up';
                        final enabled = file['enabled'] != false;
                        final selected = _selected == index;
                        return Builder(
                          builder: (row) => Semantics(
                            selected: widget.picker ? selected : null,
                            child: InkWell(
                              onTap: !enabled
                                  ? null
                                  : () {
                                      if (widget.picker && file['icon'] == 'file') {
                                        setState(() => _selected = index);
                                      } else {
                                        _action('open', index);
                                      }
                                    },
                              onLongPress: widget.picker || up || file['deletable'] == false
                                  ? null
                                  : () => _menu(row, index),
                              child: DecoratedBox(
                                decoration: selected
                                    ? BoxDecoration(
                                        borderRadius: BorderRadius.circular(1),
                                        border: Border.all(color: text.withValues(alpha: text.a * secondary.a)),
                                      )
                                    : const BoxDecoration(),
                                child: Padding(
                                  padding: const EdgeInsets.all(5),
                                  child: Row(
                                    children: [
                                      Image.asset('assets/file/${file['icon']}.png', width: 24, height: 24),
                                      Expanded(
                                        child: Text(
                                          up ? '..' : file['name'],
                                          style: !enabled
                                              ? style.copyWith(color: Color(config['disabled']))
                                              : style,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (widget.picker)
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: Semantics(container: true, button: true, child: Material(
                      color: Color(config['accent']),
                      child: InkWell(
                        onTap: () => _action('confirm', _selected),
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            config['labels']['ok'],
                            style: style.copyWith(
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                              color: readerBrightness(Color(config['accent'])) == Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                            ),
                          ),
                        ),
                      ),
                    )),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
