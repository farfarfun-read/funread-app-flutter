import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'reading_settings.dart';
import 'service.dart';
import 'web_icon.dart';

class Catalog extends StatefulWidget {
  const Catalog({super.key, required this.chapters, required this.current});
  final List<Json> chapters;
  final int current;

  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> {
  final filter = TextEditingController();
  final scroll = ScrollController();
  late List<int> matches;
  int columns = 0;

  @override
  void initState() {
    super.initState();
    matches = List.generate(widget.chapters.length, (i) => i);
  }

  @override
  void dispose() {
    filter.dispose();
    scroll.dispose();
    super.dispose();
  }

  void focusCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final current = matches.indexOf(widget.current);
      scroll.jumpTo((current ~/ columns * 42.0).clamp(0.0, scroll.position.maxScrollExtent).toDouble());
    });
  }

  void search(String value) {
    final query = value.trim().toLowerCase();
    setState(() => matches = [
      for (final (index, chapter) in widget.chapters.indexed)
        if (query.isEmpty || (chapter['title'] as String).toLowerCase().contains(query)) index,
    ]);
    focusCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final mobile = screen.width < 776;
    if (columns != (mobile ? 1 : 2)) {
      columns = mobile ? 1 : 2;
      focusCurrent();
    }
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
        height: mobile ? screen.height : math.min(screen.height * .62, 520.0) + 78,
        child: Material(color: Colors.transparent,
          child: Ink(decoration: popupPaper(theme),
            padding: mobile ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(vertical: 20, horizontal: 22),
            child: Column(children: [
              Row(children: [
                Text('目录', style: TextStyle(color: accent, fontFamily: 'Noto Serif CJK SC',
                  fontSize: 17, height: 24/17, fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Text('(${matches.length}/${widget.chapters.length})',
                  style: TextStyle(color: accent.withValues(alpha: .75), fontSize: 12)),
                const SizedBox(width: 12),
                Expanded(child: Align(alignment: Alignment.centerRight, child: SizedBox(width: 220, height: 24,
                  child: TextField(controller: filter, onChanged: search, style: TextStyle(color: ink, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: '筛选章节', hintStyle: TextStyle(color: muted),
                      filled: true, fillColor: Color(night ? 0xff1a1f2b : 0xffffffff),
                      isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(night ? 0xff4b5262 : 0xffdcdfe6))),
                      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: Color(0xff409eff))),
                      prefixIconConstraints: const BoxConstraints.tightFor(width: 27),
                      prefixIcon: Icon(WebIcons.search, size: 12, color: muted),
                      suffixIconConstraints: const BoxConstraints.tightFor(width: 24),
                      suffixIcon: filter.text.isEmpty ? null : IconButton(
                        padding: EdgeInsets.zero, icon: Icon(Icons.cancel_outlined, size: 15, color: ink),
                        tooltip: '清空', onPressed: () { filter.clear(); search(''); }),
                    )),
                ))),
              ]),
              const SizedBox(height: 14),
              Expanded(child: matches.isEmpty
                ? Center(child: Text('未找到匹配章节', style: TextStyle(color: ink)))
                : ListView.builder(controller: scroll, itemCount: (matches.length / columns).ceil(), itemExtent: 42,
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
    return Align(alignment: Alignment.centerLeft, child: panel);
  }
}
