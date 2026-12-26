import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/chapterEditor');

class ChapterEditorPanel extends StatefulWidget {
  const ChapterEditorPanel({super.key});

  @override
  State<ChapterEditorPanel> createState() => _ChapterEditorState();
}

class _ChapterEditorState extends State<ChapterEditorPanel> {
  // Outer 4dp plus inner 8dp keeps text inset while the underline spans the field.
  // RenderEditable reserves the cursor width and a one-pixel gap on the trailing edge.
  static const _caretMargin = 3.0;
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _field = GlobalKey();
  Map? _config;
  int _revision = -1;
  String? _error;
  bool _menuOpen = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'loading') setState(() => _loading = call.arguments as bool);
      if (call.method == 'content') _display(call.arguments);
      if (call.method == 'title') setState(() => _config!['chapterTitle'] = call.arguments);
      if (call.method == 'dismissPicker' && _menuOpen) Navigator.pop(context);
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
      final initial = await _channel.invokeMapMethod('ready');
      if (mounted && initial != null) {
        if (_revision < 0) setState(() => _loading = initial['loading'] == true);
        _display(initial);
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  void _display(Map value) {
    final revision = value['revision'] as int;
    final text = value['text'] as String?;
    if (text == null || revision <= _revision) return;
    setState(() {
      _revision = revision;
      _controller.text = text;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || revision != _revision) return;
      final offset = (value['offset'] as int).clamp(0, text.length);
      if (offset == 0) {
        _scroll.jumpTo(0);
        return;
      }
      final field = _field.currentContext!;
      final painter = TextPainter(
        text: TextSpan(text: text, style: _style),
        textDirection: Directionality.of(field),
        textScaler: MediaQuery.textScalerOf(field),
      )..layout(maxWidth: field.size!.width - 16);
      final top = painter.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
      painter.dispose();
      _scroll.jumpTo(top.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  TextStyle get _style => TextStyle(
    // The original EditText lets CJK and emoji fallback fonts extend individual lines.
    fontSize: 18, height: ui.kTextHeightNone, letterSpacing: 0, color: Color(_config!['text']),
  );

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _menu(bool open) {
    _menuOpen = open;
    _channel.invokeMethod<void>(open ? 'openMenu' : 'closeMenu');
  }

  Widget _toolbar(Map config) {
    final labels = config['labels'] as Map;
    final background = Color(config['primary']);
    final dark = readerBrightness(background) == Brightness.dark;
    return Material(color: background, child: SizedBox(height: kToolbarHeight,
      child: IconTheme(data: IconThemeData(color: dark ? Colors.white70 : Colors.black54), child: Row(children: [
        Expanded(child: InkWell(onTap: () => _channel.invokeMethod<void>('title'),
          child: Container(alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsetsDirectional.only(start: 16, top: 2),
            child: Text(config['chapterTitle'], overflow: TextOverflow.ellipsis, maxLines: 1,
              style: TextStyle(color: dark ? Colors.white : Colors.black87, fontSize: 20,
                fontWeight: FontWeight.w500, letterSpacing: 0))))),
        IconButton(tooltip: labels['save'], onPressed: () => _channel.invokeMethod<void>('save'),
          icon: ImageIcon(MemoryImage(config['saveIcon']))),
        SizedBox(width: 40, child: PopupMenuButton<String>(
          padding: const EdgeInsetsDirectional.only(end: 4),
          tooltip: labels['more'], onOpened: () => _menu(true), onCanceled: () => _menu(false),
          onSelected: (action) {
            _menu(false);
            _channel.invokeMethod<void>(action);
          },
          itemBuilder: (_) => [for (final key in ['reset', 'copy'])
            PopupMenuItem(value: key, child: Text(labels[key]))],
        )),
      ]))));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: TextButton(onPressed: _load, child: Text(_error!)));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Stack(fit: StackFit.expand, children: [
        AbsorbPointer(absorbing: _loading, child: Column(children: [
          _toolbar(config),
          if (_revision >= 0) Expanded(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 16, 4, 9), child: TextField(
              key: _field, controller: _controller, scrollController: _scroll,
              readOnly: _loading, minLines: null, maxLines: null, expands: true, keyboardType: TextInputType.multiline,
              style: _style, strutStyle: StrutStyle.disabled, cursorColor: Color(config['accent']),
              decoration: InputDecoration(isCollapsed: true,
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(
                  color: Color(config['text']).withAlpha(128))),
                contentPadding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8 - _caretMargin, 3)),
              textAlignVertical: TextAlignVertical.top,
              onChanged: (text) => _channel.invokeMethod<void>('edit', {'revision': _revision, 'text': text}),
          ))),
        ])),
        if (_loading) Center(child: CircularProgressIndicator(color: Color(config['accent']))),
      ]),
    ));
  }
}
