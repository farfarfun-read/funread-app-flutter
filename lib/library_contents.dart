import 'package:flutter/material.dart';

import 'api.dart';

Future<(int, int)?> chooseChapter(
  BuildContext context,
  Library db,
  Map book,
  List<Map> chapters,
  int index,
) async {
  final marks = await db.marks(book);
  if (!context.mounted) return null;
  return showModalBottomSheet<(int, int)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _Contents(entries: chapters, marks: marks, index: index),
  );
}

class _Contents extends StatefulWidget {
  const _Contents({required this.entries, required this.marks, required this.index});
  final List<Map> entries, marks;
  final int index;

  @override
  State<_Contents> createState() => _ContentsState();
}

class _ContentsState extends State<_Contents> {
  late final _scroll = ScrollController(initialScrollOffset: widget.index * 56.0);
  String _query = '';

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.entries.indexed.where((e) => e.$2['title'].toString().contains(_query)).toList();
    return FractionallySizedBox(
      heightFactor: .85,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const TabBar(
              tabs: [
                Tab(text: '目录'),
                Tab(text: '书签'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: const InputDecoration(hintText: '搜索章节'),
                      onChanged: (value) {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        setState(() => _query = value);
                      },
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: _scroll,
                      itemExtent: 56,
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final (index, row) = rows[i];
                        return ListTile(
                          title: Text(row['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                          selected: index == widget.index,
                          onTap: () => Navigator.pop(context, (index, 0)),
                        );
                      },
                    ),
                  ),
                ],
              ),
              if (widget.marks.isEmpty)
                const Center(child: Text('暂无书签'))
              else
                ListView.builder(
                  itemCount: widget.marks.length,
                  itemBuilder: (context, i) {
                    final mark = widget.marks[i];
                    final index = widget.entries.indexWhere((row) => row['index'] == mark['chapterIndex']);
                    return ListTile(
                      title: Text(mark['chapterName']),
                      enabled: index >= 0,
                      subtitle: Text([mark['bookText'], mark['content']].join('\n').trim(), maxLines: 4),
                      onTap: () => Navigator.pop(context, (index, mark['chapterPos'] as int)),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
