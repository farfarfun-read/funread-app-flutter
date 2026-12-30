import 'package:flutter/material.dart';

import 'api.dart';
import 'app_labels.dart';
import 'diagnostics.dart';
import 'reader_theme.dart';
import 'search_scope.dart';
import 'source_reader.dart';

Future<String?> chooseCover(BuildContext context, Library db, Map book, Map colors, Widget Function(Map) cover) =>
    showDialog<String>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(), clipBehavior: Clip.antiAlias,
        child: ReaderTheme(config: colors, child: ChangeCoverGrid(library: db, book: book, colors: colors, cover: cover)),
      ),
    );

class ChangeCoverGrid extends StatefulWidget {
  const ChangeCoverGrid({super.key, required this.library, required this.book, required this.colors, required this.cover});

  final Library library;
  final Map book, colors;
  final Widget Function(Map) cover;

  @override
  State<ChangeCoverGrid> createState() => _ChangeCoverGridState();
}

class _ChangeCoverGridState extends State<ChangeCoverGrid> {
  late final String _name = widget.book['name'];
  late final String _author = bookAuthor(widget.book['author'] ?? '');
  late final _default = {
    'bookUrl': '', 'origin': '', 'name': _name, 'author': _author,
    'coverUrl': 'use_default_cover', 'originName': '默认封面',
  };
  final _rows = <Map>[];
  int _request = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(cached: true);
  }

  bool _matches(Map row) => row['name'] == _name && (row['author'] ?? '') == _author &&
      (row['coverUrl'] ?? '').isNotEmpty;

  Future<void> _load({bool cached = false}) async {
    final id = ++_request;
    bool active() => mounted && id == _request;
    setState(() {
      _rows.clear();
      _error = null;
      _loading = true;
    });
    final db = widget.library;
    try {
      if (cached) {
        final rows = await db.candidates(_name);
        if (!active()) return;
        final matches = rows.where(_matches).toList();
        if (matches.length > 1) {
          _rows.addAll(matches);
          return;
        }
      }
      final sources = (await db.allSources(false)).where(const SearchScope().accepts).toList();
      if (!active() || sources.isEmpty) return;
      final results = List<Map?>.filled(sources.length, null);
      var cursor = 0;
      Future<void> worker() async {
        while (active() && cursor < sources.length) {
          final index = cursor++;
          final raw = sources[index];
          try {
            if (!hasSearchCover(raw)) continue;
            final source = await db.runtimeSource(raw);
            if (!active()) return;
            final hits = await onlineResults(source, source['searchUrl'], key: _name, firstOnly: true)
                .timeout(const Duration(minutes: 1));
            if (!active() || hits.isEmpty || !_matches(hits.first)) continue;
            final row = hits.first;
            await db.cacheCandidates(raw, _name, [row], coverOnly: true);
            if (!active()) return;
            results[index] = row;
            final seen = <String>{};
            setState(() {
              _rows.clear();
              for (final hit in results.nonNulls) {
                if (seen.add(hit['bookUrl'])) _rows.add(hit);
              }
            });
          } catch (error, stack) {
            if (active() && diagnostics.debug) diagnostics.record('封面换源', error, stack);
          }
        }
      }
      await Future.wait(List.generate(db.sourceWorkers(sources.length), (_) => worker()));
    } catch (error) {
      if (active()) _error = '$error';
    } finally {
      if (active()) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    const captionHeight = 1.25;
    final caption = (MediaQuery.textScalerOf(context).scale(16) * captionHeight).ceilToDouble();
    final density = MediaQuery.devicePixelRatioOf(context);
    return Scaffold(
      backgroundColor: Color(colors['background']),
      appBar: AppBar(
        primary: false, automaticallyImplyLeading: false, elevation: 5,
        title: Text(context.label('change_cover_source', '封面换源'), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _loading ? context.label('stop', '停止') : context.label('refresh', '刷新'),
            icon: _loading ? const Icon(Icons.stop) : const ImageIcon(AssetImage('assets/navigation/refresh_black_24dp.png')),
            onPressed: _loading ? () => setState(() { _request++; _loading = false; }) : _load,
          ),
        ],
      ),
      primary: false,
      body: Column(children: [
        SizedBox(height: 2, child: _loading ? LinearProgressIndicator(color: Color(colors['accent'])) : null),
        if (_error != null) Text(_error!, maxLines: 2, overflow: TextOverflow.ellipsis),
        Expanded(child: LayoutBuilder(builder: (context, bounds) {
          // CoverImageView.onMeasure truncates 7:5 in physical pixels.
          final width = ((bounds.maxWidth / 3 - 24).clamp(0.0, bounds.maxWidth) * density).round();
          final height = (width * 7 ~/ 5) / density;
          return GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3, mainAxisExtent: height + caption + 32,
            ),
            itemCount: _rows.length + 1,
            itemBuilder: (context, index) {
              final row = index == 0 ? _default : _rows[index - 1];
              return InkWell(
                key: ValueKey(row['bookUrl']),
                onTap: () => Navigator.pop(context, row['coverUrl']),
                child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                  SizedBox(width: double.infinity, height: height, child: Semantics(
                    image: true, label: context.label('img_cover', '封面'), child: widget.cover(row),
                  )),
                  const SizedBox(height: 8),
                  Text(row['originName'], textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, height: captionHeight, letterSpacing: 0, color: Color(colors['text']))),
                ])),
              );
            },
          );
        })),
      ]),
    );
  }
}
