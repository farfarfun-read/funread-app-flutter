import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'empty.dart';
import 'reading_settings.dart';
import 'service.dart';
import 'web_icon.dart';

class Catalog extends StatefulWidget {
  const Catalog({super.key, required this.chapters, required this.current,
    required this.initialQuery, required this.onQuery});
  final String? initialQuery;
  final ValueChanged<String> onQuery;
  final List<Json> chapters;
  final int current;

  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> {
  // Each 42px chapter row has a separate one-pixel bottom rule.
  static const rowHeight = 43.0;
  final filter = TextEditingController();
  final scroll = ScrollController();
  late List<int> matches;
  int columns = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mobile = MediaQuery.sizeOf(context).width < 776;
    final next = mobile ? 1 : 2;
    if (columns == next) return;
    final query = columns == 0 ? widget.initialQuery : null;
    columns = next;
    filter.text = query ?? '';
    matches = matching(filter.text);
    // The drawer mounts its list at the top on first open. Reopening the
    // drawer and every desktop visit reveal the current chapter.
    if (!mobile || query != null) focusCurrent(first: query == null);
  }

  @override
  void dispose() {
    filter.dispose();
    scroll.dispose();
    super.dispose();
  }

  void focusCurrent({bool first = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final row = math.max(0, matches.indexOf(widget.current) ~/ columns);
      var offset = row * rowHeight;
      var limit = scroll.position.maxScrollExtent;
      if (first) {
        // On first reveal the Vue list has measured its initial 30 rows.
        // At the end it still estimates the last window at 42px without
        // the rule. Once visible these rows use the measured 43px height.
        const window = 30;
        final rows = (matches.length / columns).ceil();
        final pending = (rows - window).clamp(0, window);
        offset -= math.max(0, row - (rows - pending));
        limit = math.max(0.0, limit - pending);
      }
      scroll.jumpTo(offset.clamp(0.0, limit).toDouble());
    });
  }

  List<int> matching(String value) {
    final query = value.trim().toLowerCase();
    return [
      for (final (index, chapter) in widget.chapters.indexed)
        if (query.isEmpty || (chapter['title'] as String).toLowerCase().contains(query)) index,
    ];
  }

  void search(String value) {
    widget.onQuery(value);
    setState(() => matches = matching(value));
    focusCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final mobile = screen.width < 776;
    final theme = service.config['theme'] as int;
    final night = theme == 6;
    final ink = Color(night ? 0xffc8cdd3 : 0xff1f2329);
    final accent = Color(night ? 0xffff7a8a : 0xffc8233a);
    final muted = Color(night ? 0xffa3aab8 : 0xffa8abb2);
    Widget chapter(int index) {
      final selected = index == widget.current;
      return Expanded(child: Semantics(button: true, selected: selected,
        child: InkWell(onTap: () => Navigator.pop(context, index),
          borderRadius: BorderRadius.circular(6), hoverColor: const Color(0x14105ffa),
          child: Container(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(widget.chapters[index]['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: selected ? accent : ink,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal))))));
    }

    final panel = SizedBox(
        width: mobile ? screen.width * .84 : null,
        height: mobile ? screen.height : matches.isEmpty ? null : math.min(screen.height * .62, 520.0) + 78,
        child: Material(color: Colors.transparent,
          child: Ink(decoration: popupPaper(theme),
            padding: mobile ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(vertical: 20, horizontal: 22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Text('目录', style: TextStyle(color: accent, fontFamily: 'Noto Serif CJK SC',
                  fontSize: 17, height: (mobile ? 25 : 24)/17, fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Padding(padding: EdgeInsets.only(top: mobile ? 4 : 3),
                  child: Text('(${matches.length}/${widget.chapters.length})',
                    style: TextStyle(color: accent.withValues(alpha: .75), fontSize: 12))),
                const SizedBox(width: 12),
                Expanded(child: Align(alignment: Alignment.centerRight, child: SizedBox(width: 220, height: 24,
                  child: TextField(controller: filter, onChanged: search, style: TextStyle(color: ink, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: '筛选章节', hintStyle: TextStyle(color: muted),
                      filled: true, fillColor: Color(night ? 0xff1a1f2b : 0xffffffff),
                      isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(night ? 0xff4b5262 : 0xffdcdfe6))),
                      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: Color(0xff409eff))),
                      prefixIconConstraints: const BoxConstraints.tightFor(width: 27),
                      prefixIcon: Icon(WebIcons.search, size: 12, color: muted),
                      suffixIconConstraints: const BoxConstraints.tightFor(width: 24),
                      suffixIcon: filter.text.isEmpty ? null : Semantics(label: '清空', child: IconButton(
                        padding: EdgeInsets.zero, icon: Icon(Icons.cancel_outlined, size: 15, color: ink),
                        onPressed: () { filter.clear(); search(''); })),
                    )),
                ))),
              ]),
              const SizedBox(height: 14),
              if (matches.isEmpty)
                Flexible(child: EmptyState('未找到匹配章节', night: night, width: 64))
              else
                Expanded(child: ListView.builder(controller: scroll,
                    itemCount: (matches.length / columns).ceil(), itemExtent: rowHeight,
                    itemBuilder: (ctx, row) {
                      final first = row * columns;
                      return Container(decoration: BoxDecoration(border: Border(bottom: BorderSide(
                          color: Color(night ? 0x14ffffff : 0x12000000)))),
                        child: Row(spacing: 12, children: [
                          chapter(matches[first]),
                          if (columns == 2 && first + 1 < matches.length) chapter(matches[first + 1]),
                        ]));
                    })),
            ])),
        ));
    if (!mobile) return readerPopover(screen, panel);
    return Align(alignment: Alignment.centerLeft, child: readerDrawer(panel, night));
  }
}
