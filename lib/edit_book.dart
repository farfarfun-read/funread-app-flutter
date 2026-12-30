import 'package:flutter/material.dart';

import 'api.dart' show bookCoverPath;

class EditBookScreen extends StatefulWidget {
  const EditBookScreen({
    super.key,
    required this.book,
    required this.cover,
    required this.pick,
    required this.save,
  });
  final Map book;
  final Widget Function(String path, String name, String author) cover;
  final Future<String?> Function(bool local) pick;
  final Future<void> Function(Map draft) save;

  @override
  State<EditBookScreen> createState() => _EditBookScreenState();
}

class _EditBookScreenState extends State<EditBookScreen> {
  final _fields = {
    for (final name in ['name', 'author', 'cover', 'intro']) name: TextEditingController(),
  };
  late int _type;
  late String _preview;
  bool _importingCover = false, _saving = false;
  @override
  void initState() {
    super.initState();
    final book = widget.book;
    final int kind = book['type'];
    _type = kind & 32 != 0
        ? 1
        : kind & 64 != 0
        ? 2
        : 0;
    _preview = bookCoverPath(book) ?? '';
    _fields['name']!.text = book['name'];
    _fields['author']!.text = book['author'];
    _fields['cover']!.text = _display(_preview);
    _fields['intro']!.text = book['customIntro'] ?? book['intro'] ?? '';
  }

  String _display(String path) => path.startsWith('data:image/') ? '本地图片' : path;
  String get _path {
    final value = _fields['cover']!.text.trim();
    return value == _display(_preview) ? _preview : value;
  }

  Future<void> _send(String action) async {
    if (_saving || _importingCover) return;
    try {
      if (action == 'save') {
        setState(() => _saving = true);
        await widget.save({
          'type': _type,
          for (final entry in _fields.entries) entry.key: entry.key == 'cover' ? _path : entry.value.text,
        });
        if (mounted) Navigator.pop(context);
      } else {
        setState(() => _importingCover = true);
        final path = action == 'refresh' ? _path : await widget.pick(action == 'choose');
        if (mounted && path != null) {
          setState(() {
            _preview = path;
            _fields['cover']!.text = _display(path);
          });
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _importingCover = false;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const labels = {
      'title': '编辑书籍',
      'save': '保存',
      'name': '书名',
      'author': '作者',
      'intro': '简介',
      'image': '封面',
      'choose': '本地',
      'change': '换源',
      'refresh': '刷新',
      'type': '类型',
      'cover': '封面链接',
    };
    const types = ['文本', '音频', '图片'];
    final palette = Theme.of(context).colorScheme;
    final accent = palette.primary;
    final fg = palette.onSurface;
    final background = palette.surface;
    final secondary = palette.onSurfaceVariant;
    Widget field(String name, {bool multi = false}) => TextField(
      controller: _fields[name],
      maxLines: multi ? null : 1,
      readOnly: name == 'cover' && _importingCover,
      textInputAction: multi ? TextInputAction.newline : TextInputAction.next,
      style: TextStyle(color: fg, fontSize: 18),
      cursorColor: accent,
      decoration: InputDecoration(
        labelText: labels[name],
        isDense: true,
        contentPadding: EdgeInsets.fromLTRB(4, multi ? 8 : 10, 4, multi ? 2 : 6),
        labelStyle: TextStyle(color: name == 'cover' ? accent : secondary),
        floatingLabelStyle: TextStyle(fontSize: 16, color: accent),
        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: secondary)),
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
      ),
    );
    return Scaffold(
      backgroundColor: background,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(labels['title']!, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: labels['save'],
            icon: const Icon(Icons.save_outlined),
            onPressed: _importingCover || _saving ? null : () => _send('save'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 90,
                  height: 126,
                  child: Semantics(
                    label: labels['image'],
                    image: true,
                    child: _importingCover
                        ? const Center(child: CircularProgressIndicator())
                        : widget.cover(_preview, _fields['name']!.text, _fields['author']!.text),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 5, right: 9),
                    child: Column(children: [field('name'), field('author')]),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 12),
                    Text(labels['type']!, style: TextStyle(color: secondary)),
                    const SizedBox(width: 10),
                    Flexible(
                      child: SizedBox(
                        width: 87,
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _type,
                            isDense: true,
                            isExpanded: true,
                            style: TextStyle(fontSize: 16, color: fg),
                            items: [
                              for (final (i, label) in types.indexed)
                                DropdownMenuItem(value: i, child: Text(label)),
                            ],
                            onChanged: widget.book['origin'] == 'loc_book'
                                ? null
                                : (value) {
                                    if (value != null) setState(() => _type = value);
                                  },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: field('cover', multi: true)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 6, 5, 0),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 5,
                    children: [
                      for (final key in ['choose', 'change', 'refresh'])
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: secondary,
                            padding: const EdgeInsets.all(5),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            side: BorderSide(color: secondary),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(1)),
                            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
                          ),
                          onPressed: _importingCover ? null : () => _send(key),
                          child: Text(labels[key]!, style: const TextStyle(fontSize: 14)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: field('intro', multi: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
