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
    return Align(alignment: mobile ? Alignment.centerLeft : Alignment.topCenter,
      child: SizedBox(
        width: mobile ? screen.width * .84 : (service.config['readWidth'] as num).toDouble() - 33,
        height: mobile ? screen.height : math.min(screen.height * .62, 520.0) + 82,
        child: Material(color: Colors.transparent, clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(mobile ? 0 : 12),
          child: Ink(decoration: popupPaper(theme),
            padding: mobile ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(vertical: 20, horizontal: 22),
            child: Column(children: [
              Row(children: [
                Text('目录', style: TextStyle(color: accent, fontFamily: 'Noto Serif CJK SC',
                  fontSize: 17, fontWeight: FontWeight.bold)),
                Text(' (${matches.length}/${widget.chapters.length})',
                  style: TextStyle(color: accent.withValues(alpha: .75), fontSize: 12)),
                const SizedBox(width: 12),
                Expanded(child: Align(alignment: Alignment.centerRight, child: SizedBox(width: 220, height: 28,
                  child: TextField(controller: filter, onChanged: search, style: TextStyle(color: ink, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: '筛选章节', hintStyle: TextStyle(color: ink),
                      isDense: true, contentPadding: EdgeInsets.zero, border: const OutlineInputBorder(),
                      prefixIcon: Icon(WebIcons.search, size: 14, color: ink),
                      suffixIcon: filter.text.isEmpty ? null : IconButton(
                        padding: EdgeInsets.zero, icon: Icon(Icons.cancel_outlined, size: 15, color: ink),
                        tooltip: '清空', onPressed: () { filter.clear(); search(''); }),
                    )),
                ))),
              ]),
              const SizedBox(height: 14),
              Expanded(child: matches.isEmpty
                ? Center(child: Text('未找到匹配章节', style: TextStyle(color: ink)))
                : GridView.builder(controller: scroll, itemCount: matches.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns, mainAxisExtent: 42, crossAxisSpacing: 12),
                    itemBuilder: (ctx, i) {
                      final index = matches[i];
                      final selected = index == widget.current;
                      return Semantics(button: true, selected: selected,
                        child: InkWell(onTap: () => Navigator.pop(ctx, index),
                          child: Container(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(border: Border(bottom: BorderSide(
                              color: Color(night ? 0x14ffffff : 0x12000000)))),
                            child: Text(widget.chapters[index]['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, color: selected ? accent : ink,
                                fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
                          )));
                    })),
            ])),
        )));
  }
}
