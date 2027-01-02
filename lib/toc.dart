import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'reader_theme.dart' show middleEllipsis, readerBrightness, readerMenuButton, readerMenuOption;

import 'bookmarks.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'toc_search.dart';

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
    this.onBookmark,
    this.onStop,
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
  final Future<void> Function()? onBookmark;
  final VoidCallback? onStop;
  final bool useReplace;
  final VoidCallback? onRule;
  final bool splitLong;
  final ValueChanged<bool>? onSplit;
  final List<Map> entries;
  final Set<int>? cached;
  final int index;
  final Future<List> Function() load;
  final BookmarkWrite write;
  final ExportBookmarks export;
  @override
  State<TocScreen> createState() => _TocScreenState();
}

class _TocScreenState extends State<TocScreen> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 2, vsync: this);
  late bool replace = widget.useReplace;
  String rawTitle(Map row) => row['rawTitle'] ?? row['title'];
  String title(Map row) => replace ? row['title'] : row['convertedTitle'] ?? rawTitle(row);

  late List<(int, Map)> rows;
  late double shortRow, tallRow;
  double extent(Map row) => row['isVolume'] != 1 &&
      ((row['tag'] ?? '') != '' || (words && (row['wordCount'] ?? '') != '')) ? tallRow : shortRow;
  double offset(int index) => rows.take(index.clamp(0, rows.length))
      .fold<double>(0, (sum, e) => sum + extent(e.$2));
  late final scroll = ScrollController(initialScrollOffset: offset(widget.index - 1));
  final search = TextEditingController();
  String query = '';
  bool searching = false, marks = false, reverse = false, reversing = false;
  int bookmarkRevision = 0;
  bool savingBookmark = false;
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
        search.clear();
        searching = false;
      });
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  void jump(int index) {
    if (scroll.hasClients) scroll.jumpTo(offset(index).clamp(0.0, scroll.position.maxScrollExtent));
  }

  void locateCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final descending = reverse && chapterCount == null;
      final at = rows.indexWhere((e) => descending ? e.$1 <= widget.index : choice(e.$1) >= widget.index);
      jump((at < 0 ? rows.length : at) - 1);
    });
  }

  Future<void> action(Object value) async {
    switch (value) {
      case 'stop':
        widget.onStop!();
      case 'bookmark_add':
        if (savingBookmark) return;
        savingBookmark = true;
        try {
          await widget.onBookmark!();
          if (mounted) setState(() => bookmarkRevision++);
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        } finally {
          savingBookmark = false;
        }
      case final BookmarkExport format:
        try {
          final rows = await widget.load();
          if (mounted) await widget.export(rows, format);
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
          locateCurrent();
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
    search.clear();
    searching = false;
    locateCurrent();
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menuColor = Color(widget.colors?['text'] ?? theme.colorScheme.onSurface.toARGB32());
    final accent = Color(widget.colors?['accent'] ?? theme.colorScheme.primary.toARGB32());
    final background = Color(widget.colors?['background'] ?? theme.scaffoldBackgroundColor.toARGB32());
    final bottom = Color(widget.colors?['bottom'] ?? background.toARGB32());
    final toolbar = theme.appBarTheme.foregroundColor ?? (theme.useMaterial3 ? theme.colorScheme.onSurface : theme.colorScheme.onPrimary);
    final navigation = toolbar.withAlpha(0xb3);
    final bottomText = readerBrightness(bottom) == Brightness.dark ? Colors.white : Colors.black87;
    final dark = theme.brightness == Brightness.dark;
    final secondary = dark ? Colors.white70 : const Color(0xa6000000);
    final divider = Color(switch (widget.colors?['divider']) {
      final int custom when custom != 0xffe3e3e3 && custom != 0xff444444 => custom,
      _ => dark ? 0xff363636 : 0x8fe0e0e0,
    });
    final detail = theme.textTheme.bodySmall?.copyWith(letterSpacing: 0);
    final scale = MediaQuery.textScalerOf(context);
    shortRow = 24 + (scale.scale(14) * 1.5).clamp(24.0, double.infinity);
    tallRow = 24 + scale.scale(14) * 1.5 + scale.scale(12) * 5 / 3;
    final matches = tocSearch(query);
    final hits = widget.entries.indexed.where((e) => matches(rawTitle(e.$2))).toList();
    rows = reverse ? hits.reversed.toList() : hits;
    final current = rows.indexWhere((e) => choice(e.$1) == widget.index);
    final opening = widget.entries.elementAtOrNull(widget.index);
    final chapter = widget.entries.elementAtOrNull(choice(widget.index))?['index'];
    return PopScope(
      canPop: !searching && !reversing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !reversing) reset();
      },
      child: AbsorbPointer(absorbing: reversing, child: Scaffold(
        backgroundColor: bottom,
        appBar: AppBar(
          leading: BackButton(color: navigation, onPressed: searching ? reset : () => Navigator.pop(context)),
          titleSpacing: 0,
          title: searching
              ? TextField(
                  autofocus: true,
                  controller: search, textInputAction: TextInputAction.search,
                  cursorColor: toolbar, style: TextStyle(color: toolbar, letterSpacing: 0),
                  decoration: InputDecoration(border: InputBorder.none, suffixIcon: IconButton(
                    tooltip: context.label('clear', '清空'), icon: Icon(Icons.close, color: toolbar),
                    onPressed: () {
                      if (query.isEmpty) return reset();
                      search.clear();
                      setState(() => query = '');
                      locateCurrent();
                    },
                  )),
                  onChanged: (value) {
                    setState(() => query = value);
                    locateCurrent();
                  },
                )
              : Center(child: TabBar(
                  controller: tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.center,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorColor: accent,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                  labelColor: toolbar, unselectedLabelColor: navigation,
                  labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 0),
                  unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
                  tabs: [
                    for (final name in [context.label('chapter_list', '目录'), context.label('bookmark', '书签')])
                      Tab(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(name))),
                  ],
                )),
          actions: [
            if (marks && !searching && widget.onBookmark != null)
              IconButton(
                tooltip: context.label('bookmark_add', '添加书签'),
                icon: const Icon(Icons.bookmark_add_outlined),
                onPressed: () => action('bookmark_add'),
              ),
            if (!searching)
              IconButton(
                tooltip: context.label('search', '搜索'),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => searching = true),
              ),
            SizedBox(width: 40, child: Padding(padding: const EdgeInsets.only(right: 4), child: readerMenuButton<Object>(
              tooltip: context.label('more_options', '更多选项'),
              icon: Icon(Icons.more_vert, color: navigation),
              onSelected: action,
              itemBuilder: (_) => [
                if (marks) ...bookmarkExportMenu(context) else ...[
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
                if (widget.onStop != null) PopupMenuItem(value: 'stop', child: Text(context.label('stop', '停止'))),
              ],
            ))),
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
                    itemExtentBuilder: (i, _) => i < rows.length ? extent(rows[i].$2) : null,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final (index, row) = rows[i];
                      final selected = choice(index) == widget.index;
                      final volume = row['isVolume'] == 1;
                      final String count = !volume && words ? row['wordCount'] ?? '' : '';
                      final String tag = !volume ? row['tag'] ?? '' : '';
                      return InkWell(
                        onTap: () => Navigator.pop(context, (choice(index), 0)),
                        onLongPress: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(title(row)))),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: !volume ? null : theme.brightness == Brightness.dark
                                ? const Color(0x634d4d4d) : const Color(0x63acacac),
                            border: Border(bottom: BorderSide(color: divider, width: 1 / MediaQuery.devicePixelRatioOf(context))),
                          ),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
                            if ((row['isVip'] == 1 || row['vip'] == true) && row['isPay'] != 1 && row['pay'] != true)
                              Padding(padding: const EdgeInsetsDirectional.only(end: 8),
                                child: Icon(Icons.lock_outline, size: 16, color: secondary)),
                            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(title(row), maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14, letterSpacing: 0, color: selected ? accent : null)),
                                if (count.isNotEmpty || tag.isNotEmpty) Row(children: [
                                  if (count.isNotEmpty) Flexible(child: Padding(
                                    padding: const EdgeInsetsDirectional.only(end: 18),
                                    child: Text(count, maxLines: 1, overflow: TextOverflow.ellipsis, style: detail),
                                  )),
                                  if (tag.isNotEmpty) Flexible(child: Text(tag, maxLines: 1,
                                      overflow: TextOverflow.ellipsis, style: detail)),
                                ]),
                              ],
                            )),
                            SizedBox.square(dimension: 24, child: selected
                                ? Icon(Icons.check, size: 16, color: secondary, semanticLabel: context.label('success', '成功'))
                                : !volume && widget.cached?.contains(row['index']) == false
                                ? ImageIcon(const AssetImage('assets/navigation/outline_cloud_24.png'),
                                    size: 16, color: secondary, semanticLabel: '未缓存')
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
                      child: Container(height: 36, alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: middleEllipsis(opening == null ? '' : "${rawTitle(opening)}(${widget.index + 1}/${widget.entries.length})",
                          TextStyle(fontSize: 12, letterSpacing: 0, color: bottomText)),
                      ),
                    )),
                    for (final (key, name, icon) in [
                      ('go_to_top', '顶部', Icons.arrow_drop_up),
                      ('go_to_bottom', '底部', Icons.arrow_drop_down),
                    ])
                      IconButton(
                        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                        padding: EdgeInsets.zero, tooltip: context.label(key, name),
                        icon: Icon(icon, size: 36, color: bottomText), onPressed: () => action(name),
                      ),
                  ]),
                )),
              ],
            ),
            BookmarksScreen(
              key: ValueKey((reverse, bookmarkRevision)),
              singleBook: true,
              currentChapter: chapter is int ? original(chapter) : widget.index,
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
