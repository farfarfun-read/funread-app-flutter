import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'reader_theme.dart' show readerMenuOption;

import 'bookmarks.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;

class TocScreen extends StatefulWidget {
  const TocScreen({
    super.key,
    required this.entries,
    this.cached,
    this.colors,
    this.showWords = true,
    this.onWords,
    this.useReplace = false,
    this.onReplace,
    this.onReverse,
    this.onRule,
    this.splitLong = true,
    this.onSplit,
    required this.index,
    required this.load,
    required this.write,
    required this.export,
  });
  final Map? colors;
  final bool showWords;
  final ValueChanged<bool>? onWords, onReplace;
  final Future<int> Function(bool)? onReverse;
  final bool useReplace;
  final VoidCallback? onRule;
  final bool splitLong;
  final ValueChanged<bool>? onSplit;
  final List<Map> entries;
  final Set<int>? cached;
  final int index;
  final Future<List> Function() load;
  final BookmarkWrite write;
  final Future<void> Function(List, bool) export;
  @override
  State<TocScreen> createState() => _TocScreenState();
}

class _TocScreenState extends State<TocScreen> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 2, vsync: this);
  late final hasCounts = widget.entries.any((row) => (row['wordCount'] ?? '') != '');
  late bool replace = widget.useReplace;
  String title(Map row) => replace ? row['title'] : row['rawTitle'] ?? row['title'];

  double get extent {
    final scale = MediaQuery.textScalerOf(context);
    return 24 + (words && hasCounts ? scale.scale(14) * 1.5 + scale.scale(12) * 5 / 3
        : (scale.scale(14) * 1.5).clamp(24.0, double.infinity));
  }
  late final scroll = ScrollController(initialScrollOffset: widget.index * extent);
  String query = '';
  bool searching = false, marks = false, reverse = false, reversing = false;
  int? chapterCount;

  // The audio queue can omit volumes. Its visible indices differ from stored chapter indices.
  int choice(int i) => reverse && chapterCount != null ? widget.entries.length - 1 - i : i;
  int original(int i) => reverse && chapterCount != null ? chapterCount! - 1 - i : i;
  late bool words = widget.showWords;
  @override
  void initState() {
    super.initState();
    tabs.addListener(() {
      if (marks == (tabs.index == 1)) return;
      setState(() {
        marks = tabs.index == 1;
        query = '';
        searching = false;
      });
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    scroll.dispose();
    super.dispose();
  }

  void jump(int index) {
    if (scroll.hasClients) scroll.jumpTo((index * extent).clamp(0.0, scroll.position.maxScrollExtent));
  }

  Future<void> action(String value) async {
    switch (value) {
      case '导出 JSON' || '导出 Markdown':
        try {
          await widget.export(await widget.load(), value == '导出 Markdown');
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        }
      case 'split':
        widget.onSplit!(!widget.splitLong);
      case 'rule':
        widget.onRule!();
      case 'log':
        await Navigator.push<void>(context, MaterialPageRoute(
          builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
        ));
      case 'replace':
        setState(() => replace = !replace);
        widget.onReplace!(replace);
      case '倒序':
        if (reversing) return;
        setState(() => reversing = true);
        try {
          chapterCount = await widget.onReverse?.call(!reverse);
          if (!mounted) return;
          setState(() => reverse = !reverse);
          jump(0);
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        } finally {
          if (mounted) setState(() => reversing = false);
        }
      case '字数':
        setState(() => words = !words);
        widget.onWords?.call(words);
      case '顶部':
        jump(0);
      case '底部':
        jump(widget.entries.length);
    }
  }

  void reset() => setState(() {
    query = '';
    searching = false;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menuColor = Color(widget.colors?['text'] ?? theme.colorScheme.onSurface.toARGB32());
    final accent = Color(widget.colors?['accent'] ?? theme.colorScheme.primary.toARGB32());
    final background = Color(widget.colors?['background'] ?? theme.scaffoldBackgroundColor.toARGB32());
    final bottom = Color(widget.colors?['bottom'] ?? background.toARGB32());
    final needle = query.toLowerCase();
    final hits = widget.entries.indexed.where((e) => needle.isEmpty || title(e.$2).toLowerCase().contains(needle)).toList();
    final rows = reverse ? hits.reversed.toList() : hits;
    final current = rows.indexWhere((e) => e.$1 == widget.index);
    return PopScope(
      canPop: !searching && !reversing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !reversing) reset();
      },
      child: AbsorbPointer(absorbing: reversing, child: Scaffold(
        backgroundColor: bottom,
        appBar: AppBar(
          leading: BackButton(onPressed: searching ? reset : () => Navigator.pop(context)),
          titleSpacing: 0,
          title: searching
              ? TextField(
                  autofocus: true,
                  style: TextStyle(color: Theme.of(context).appBarTheme.foregroundColor),
                  onChanged: (value) {
                    jump(0);
                    setState(() => query = value);
                  },
                )
              : TabBar(
                  controller: tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.center,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorColor: accent,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                  tabs: [
                    Tab(text: context.label('chapter_list', '目录')),
                    Tab(text: context.label('bookmark', '书签')),
                  ],
                ),
          actions: [
            if (!searching)
              IconButton(
                tooltip: context.label('search', '搜索'),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => searching = true),
              ),
            PopupMenuButton<String>(
              tooltip: context.label('more_options', '更多选项'),
              onSelected: action,
              constraints: const BoxConstraints.tightFor(width: 196),
              menuPadding: EdgeInsets.zero,
              offset: const Offset(0, 4),
              itemBuilder: (_) => [
                if (marks) ...[
                  PopupMenuItem(value: '导出 JSON', child: Text(context.label('export', '导出'))),
                  PopupMenuItem(value: '导出 Markdown', child: Text(context.label('export_md', '导出(MD)'))),
                ] else ...[
                  if (widget.onRule != null)
                    PopupMenuItem(value: 'rule', child: Text(context.label('txt_toc_rule', 'TXT 目录规则'))),
                  if (widget.onSplit != null)
                    readerMenuOption(menuColor, 'split', context.label('split_long_chapter', '拆分超长章节'),
                        checked: widget.splitLong),
                  PopupMenuItem(value: '倒序', child: Text(context.label('reverse_toc', '反转目录'))),
                  if (widget.onReplace != null)
                    readerMenuOption(menuColor, 'replace', context.label('use_replace', '使用替换'), checked: replace),
                  readerMenuOption(menuColor, '字数', context.label('load_word_count', '加载字数'), checked: words),
                ],
                PopupMenuItem(value: 'log', child: Text(context.label('log', '日志'))),
              ],
            ),
          ],
        ),
        body: SafeArea(top: false, child: TabBarView(
          controller: tabs,
          children: [
            Column(
              children: [
                Expanded(
                  child: Material(color: background, child: ListView.builder(
                    controller: scroll,
                    itemExtent: extent,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final (index, row) = rows[i];
                      final selected = index == widget.index;
                      return InkWell(
                        onTap: () => Navigator.pop(context, (choice(index), 0)),
                        child: DecoratedBox(
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: theme.dividerColor, width: .5))),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
                            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(title(row), maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14, color: selected ? accent : null)),
                                if (words && row['isVolume'] != 1 && (row['wordCount'] ?? '') != '')
                                  Text('${row['wordCount']}', maxLines: 1, style: theme.textTheme.bodySmall),
                              ],
                            )),
                            SizedBox.square(dimension: 24, child: selected
                                ? Icon(Icons.check, size: 16, color: theme.textTheme.bodySmall?.color)
                                : row['isVolume'] != 1 && widget.cached?.contains(row['index']) == false
                                ? ImageIcon(const AssetImage('assets/navigation/outline_cloud_24.png'),
                                    size: 16, color: theme.textTheme.bodySmall?.color, semanticLabel: '未缓存')
                                : null),
                          ])),
                        ),
                      );
                    },
                  )),
                ),
                Material(elevation: 5, color: bottom, child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(children: [
                    Expanded(child: InkWell(
                      onTap: current < 0 ? null : () => jump(current),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(current < 0 ? '' : "${title(rows[current].$2)}(${current + 1}/${rows.length})",
                          style: const TextStyle(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    )),
                    for (final (key, name, icon) in [
                      ('go_to_top', '顶部', Icons.arrow_drop_up),
                      ('go_to_bottom', '底部', Icons.arrow_drop_down),
                    ])
                      IconButton(
                        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                        padding: EdgeInsets.zero, tooltip: context.label(key, name),
                        icon: Icon(icon, size: 36), onPressed: () => action(name),
                      ),
                  ]),
                )),
              ],
            ),
            BookmarksScreen(
              key: ValueKey(reverse),
              singleBook: true,
              query: marks ? query : '',
              load: widget.load,
              write: widget.write,
              export: widget.export,
              open: (mark) async {
                final at = original(mark['chapterIndex']);
                final index = widget.entries.indexWhere((row) => row['index'] == at);
                if (index < 0) throw const FormatException('书签所在章节已变更');
                Navigator.pop(context, (choice(index), mark['chapterPos'] as int));
              },
            ),
          ],
        )),
      )),
    );
  }
}
