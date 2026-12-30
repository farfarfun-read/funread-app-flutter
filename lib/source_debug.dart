import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'dart:async';

import 'app_labels.dart';
import 'document.dart';
import 'reader_theme.dart';
import 'source_reader.dart' show DebugPage, SourceDebugRun, SourceRequestGroup;

Future<void> showSourceText(BuildContext context, Map config, ValueChanged<String> link, String title, String text,
    {bool markdown = false}) {
  final color = Color(config['secondary']);
  final foreground = readerBrightness(Color(config['primary'])) == Brightness.dark ? Colors.white : Colors.black87;
  return readerDialog<void>(
    context: context,
    builder: (dialog) => ReaderTheme(config: config, child: FractionallySizedBox(heightFactor: .9, child: Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Color(config['background']),
      shape: const RoundedRectangleBorder(),
      child: Column(children: [
        AppBar(
          primary: false, automaticallyImplyLeading: false, elevation: 0,
          title: Text(title),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: foreground),
              onPressed: () => Navigator.pop(dialog),
              child: Text(context.label('close', '关闭')),
            ),
          ],
        ),
        Expanded(child: markdown
            ? ReaderDocument(content: text, markdown: true, color: color, link: (url) async => link(url))
            : Scrollbar(child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SizedBox(width: double.infinity, child: SelectableText(text, style: TextStyle(color: color))),
              ))),
      ]),
    ))),
  );
}

class SourceDebugScreen extends StatefulWidget {
  const SourceDebugScreen({
    super.key,
    required this.book,
    required this.keyword,
    this.choices = const {},
    this.refresh,
    required this.run,
    required this.scan,
    required this.link,
  });
  final bool book;
  final String keyword;
  final Map<String, String> choices;
  final Future<Map<String, String>> Function()? refresh;
  final Stream<String> Function(String key, bool raw, SourceDebugRun capture) run;
  final Future<String?> Function() scan;
  final ValueChanged<String> link;

  @override
  State<SourceDebugScreen> createState() => _SourceDebugScreenState();
}

class _SourceDebugScreenState extends State<SourceDebugScreen> {
  late Map _config;
  StreamSubscription<String>? _stream;
  SourceDebugRun? _capture;
  final _refreshes = SourceRequestGroup();
  int _run = 0;

  final _query = TextEditingController();
  final _focus = FocusNode();
  String _explore = '系统::http://xxx';
  final _logs = <Map>[];
  final _state = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() => _state['help'] = _focus.hasFocus));
    _state.addAll({'keyword': widget.keyword, 'help': widget.book});
    _setChoices(widget.choices);
    if (!widget.book) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit('');
      });
    } else if (widget.refresh != null) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _stop();
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _setChoices(Map<String, String> options) {
    final choices = [
      for (final e in options.entries)
        if (e.value.trim().isNotEmpty) [e.key, '${e.key}::${e.value}'],
    ];
    _state['choices'] = choices;
    _explore = choices.isEmpty ? '系统::http://xxx' : choices.first[1];
    if (_explore.startsWith('ERROR:')) _exploreError(options[choices.first[0]] ?? '');
  }

  void _exploreError(String text) {
    _state['help'] = false;
    _logs.add({'text': '获取发现出错\n$text', 'links': const []});
  }

  void _stop() {
    _run++;
    _refreshes.cancel();
    _capture?.cancel();
    _capture = null;
    _stream?.cancel();
    _stream = null;
    _logs.clear();
    _state['loading'] = false;
  }

  Future<void> _refresh() async {
    _stop();
    final request = _run;
    setState(() {
      _state['help'] = true;
      _setChoices(const {});
    });
    try {
      final choices = widget.refresh == null ? widget.choices : await _refreshes.run(widget.refresh!);
      if (mounted && request == _run) setState(() => _setChoices(choices));
    } catch (error) {
      if (mounted && request == _run) setState(() => _exploreError('$error'));
    }
  }

  void _submit(String key, {bool raw = false}) {
    if (widget.book && key.trim().isEmpty) return;
    _query.value = TextEditingValue(
      text: key,
      selection: TextSelection.collapsed(offset: key.length),
    );
    _focus.unfocus();
    _stop();
    final request = _run;
    final capture = _capture = SourceDebugRun();
    setState(() {
      _state['help'] = false;
      _state['loading'] = true;
    });
    void append(String text) {
      if (!mounted || request != _run) return;
      final links = [
        for (final match in RegExp(r'https?://[^\s<>"]+').allMatches(text)) [match.start, match.end, match[0]],
      ];
      setState(() => _logs.add({'text': text, 'links': links}));
    }

    _stream = widget
        .run(key, raw, capture)
        .listen(
          append,
          onError: (Object error) => append('调试失败  $error'),
          onDone: () {
            if (mounted && request == _run) setState(() => _state['loading'] = false);
          },
        );
  }

  Future<void> _action(Object name) async {
    if (name is DebugPage) {
      await showSourceText(context, _config, widget.link, widget.book ? 'html' : 'Html', _capture?.pages[name] ?? '');
    } else if (name == 'refresh') {
      await _refresh();
    } else if (name == 'help') {
      final text = await rootBundle.loadString('android/app/src/main/assets/web/help/md/debugHelp.md');
      if (mounted) await showSourceText(context, _config, widget.link, context.label('help', '帮助'), text, markdown: true);
    } else if (name == 'scan') {
      final text = await widget.scan();
      if (text != null && mounted) _submit(text);
    } else if (name == 'clear') {
      setState(_stop);
    } else {
      _submit(_query.text.isEmpty ? widget.keyword : _query.text, raw: name == 'raw');
    }
  }

  Future<void> _choose() async {
    final List choices = _state['choices'];
    if (choices.isEmpty) return;
    final index = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('选择发现'),
        children: [
          for (final (i, item) in choices.indexed)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, i), child: Text(item[0])),
        ],
      ),
    );
    if (!mounted || index == null || !identical(choices, _state['choices'])) return;
    _explore = choices[index][1];
    _submit(_explore);
  }

  void _shortcut(String name, String label) {
    if (name == 'explore' && label.startsWith('ERROR:')) return;
    final query = _query.text;
    switch (name) {
      case 'info':
        _submit(query);
      case 'toc':
      case 'content':
        final prefix = name == 'toc' ? '++' : '--';
        if (query.trim().isEmpty || query.length <= 2) {
          _query.value = TextEditingValue(text: prefix, selection: const TextSelection.collapsed(offset: 2));
          _focus.requestFocus();
        } else {
          _submit(query.startsWith(prefix) ? query : '$prefix$query');
        }
      default:
        _submit(label);
    }
  }

  Widget _button(String name, String label) {
    final config = _config;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: Color(config['button']),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          highlightColor: Color(config['press']),
          onTap: () => _shortcut(name, label),
          onLongPress: name == 'explore' ? _choose : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: Color(config['text'])),
            ),
          ),
        ),
      ),
    );
  }

  Widget _help() => SingleChildScrollView(
    child: ColoredBox(
      color: Color(_config['background']),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle(
          style: TextStyle(fontSize: 14, color: Color(_config['secondary'])),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('调试搜索>>输入关键字，如：'),
              Row(
                children: [
                  Flexible(child: _button('keyword', _state['keyword'])),
                  _button('system', '系统'),
                ],
              ),
              const Text('调试发现>>输入发现URL，如：'),
              _button('explore', _explore),
              const Text('调试详情页>>输入详情页URL，如：'),
              _button('info', 'https://m.qidian.com/book/1015609210'),
              const Text('调试目录页>>输入目录页URL，如：'),
              _button('toc', '++https://www.zhaishuyuan.com/read/30394'),
              const Text('调试正文页>>输入正文页URL，如：'),
              _button('content', '--https://www.zhaishuyuan.com/chapter/30394/20940996'),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    final bool book = widget.book;
    const labels = {'title': '调试', 'clear': '清除', 'search': '搜索', 'scan': '扫码', 'more': '更多'};
    final config = _config = {
      'primary': Theme.of(context).primaryColor.toARGB32(),
      'background': palette.surface.toARGB32(),
      'text': palette.onSurface.toARGB32(),
      'secondary': palette.onSurfaceVariant.toARGB32(),
      'button': palette.surfaceContainerHighest.toARGB32(),
      'press': palette.primaryContainer.toARGB32(),
      'accent': palette.primary.toARGB32(),
      'labels': labels,
      'hint': context.label('search_book_key', '搜索书名、作者'),
    };
    final actions = <Object, String>{
      if (book) ...{
        DebugPage.search: context.label('search_src', '搜索源码'),
        DebugPage.book: context.label('boo_src', '书籍源码'),
        DebugPage.toc: context.label('toc_src', '目录源码'),
      } else DebugPage.list: context.label('list_src', '列表源码'),
      DebugPage.content: context.label('content_src', '正文源码'),
      if (book) ...{
        'refresh': context.label('refresh_explore', '刷新发现'),
        'help': context.label('help', '帮助'),
      },
      'restart': '重新调试',
      if (book) 'raw': '网页源码',
      'clear': '停止并清空',
    };
    return Scaffold(
      backgroundColor: Color(config['background']),
      appBar: AppBar(
        leading: const BackButton(),
        titleSpacing: book ? 0 : null,
        title: book
            ? ReaderSearchField(
                config: config,
                controller: _query,
                focusNode: _focus,
                onSubmitted: _submit,
                onChanged: (_) {},
              )
            : Text(labels['title']!),
        actions: [
          if (book)
            IconButton(
              tooltip: labels['scan'],
              onPressed: () => _action('scan'),
              icon: const Icon(Icons.qr_code_scanner),
            ),
          PopupMenuButton<Object>(
            tooltip: labels['more'],
            onSelected: _action,
            itemBuilder: (_) => [
              for (final item in actions.entries) PopupMenuItem(value: item.key, child: Text(item.value)),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            if (_logs.isNotEmpty)
              ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: _logs.length,
                itemBuilder: (_, i) => _LogEntry(key: ObjectKey(_logs[i]), entry: _logs[i], link: widget.link),
              ),
            if (_state['loading'] == true)
              Positioned(
                top: 6,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox.square(
                    dimension: 36,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(config['accent'])),
                  ),
                ),
              ),
            if (_state['help'] == true) _help(),
          ],
        ),
      ),
    );
  }
}

class _LogEntry extends StatefulWidget {
  const _LogEntry({super.key, required this.entry, required this.link});
  final ValueChanged<String> link;
  final Map entry;

  @override
  State<_LogEntry> createState() => _LogEntryState();
}

class _LogEntryState extends State<_LogEntry> {
  final _taps = <TapGestureRecognizer>[];
  final _spans = <TextSpan>[];

  @override
  void initState() {
    super.initState();
    final String text = widget.entry['text'];
    var offset = 0;
    for (final link in widget.entry['links'] as List) {
      final int start = link[0], end = link[1];
      final tap = TapGestureRecognizer()..onTap = () => widget.link(link[2]);
      _taps.add(tap);
      _spans.add(TextSpan(text: text.substring(offset, start)));
      _spans.add(
        TextSpan(
          text: text.substring(start, end),
          recognizer: tap,
          style: const TextStyle(color: Colors.blue, decoration: TextDecoration.underline),
        ),
      );
      offset = end;
    }
    _spans.add(TextSpan(text: text.substring(offset)));
  }

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(child: Text.rich(TextSpan(children: _spans)));
}
