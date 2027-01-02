import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import 'document.dart';
import 'open_android_file.dart';
import 'reader_theme.dart';
import 'source_reader.dart';

class DictPanel extends StatefulWidget {
  const DictPanel({
    super.key, required this.colors, required this.rules, required this.word,
    this.lookup = dictionaryLookup, this.open = openAndroidPage,
  });

  final Map colors;
  final List<Map> rules;
  final String word;
  final Future<String> Function(Map, String) lookup;
  final Future<void> Function(Uri) open;

  @override
  State<DictPanel> createState() => _DictState();
}

class _DictState extends State<DictPanel> {
  final _requests = SourceRequestGroup();
  int _selected = 0;
  late Future<String> _result = _lookup();

  Future<String> _lookup() => _requests.run(() => widget.lookup(widget.rules[_selected], widget.word));

  void _select(int index) {
    if (_selected == index) return;
    _requests.cancel();
    setState(() {
      _selected = index;
      _result = _lookup();
    });
  }

  @override
  void dispose() {
    _requests.cancel();
    super.dispose();
  }

  Future<bool> _link(String url) async {
    try {
      await widget.open(sourceUri(url));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法打开词典链接')));
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final accent = Color(colors['accent'] ?? colors['primary']);
    final background = Color(colors['background']);
    final secondary = readerBrightness(background) == Brightness.dark ? const Color(0xb3ffffff) : const Color(0xa6000000);
    final scroll = widget.rules.length > 4;
    return ReaderTheme(config: colors, child: Dialog(
      backgroundColor: background, insetPadding: const EdgeInsets.all(16),
      elevation: 20, shadowColor: Colors.black87,
      shape: const RoundedRectangleBorder(),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.rules.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 16), child: DefaultTabController(
            length: widget.rules.length, child: TabBar(
              indicatorColor: accent, labelColor: Color(colors['text']), unselectedLabelColor: secondary,
              labelStyle: const TextStyle(fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.w500),
              unselectedLabelStyle: const TextStyle(fontSize: 14, letterSpacing: 0),
              labelPadding: EdgeInsets.symmetric(horizontal: scroll ? 16 : 4),
              isScrollable: scroll, onTap: _select,
              tabs: [for (final rule in widget.rules)
                Tab(child: Text(rule['name'], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis))],
            ),
          )),
        Flexible(child: SingleChildScrollView(
          key: ValueKey(_selected),
          child: Container(
            width: double.infinity, constraints: const BoxConstraints(minHeight: 60),
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.all(16),
            child: widget.rules.isEmpty ? const Text('请在规则管理中启用词典') : FutureBuilder<String>(
              future: _result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Center(child: CircularProgressIndicator(color: accent, strokeWidth: 3));
                }
                if (snapshot.hasError) return const Text('查词失败，请检查网络或字典规则');
                if (snapshot.requireData.trim().isEmpty) return const Text('未找到释义');
                return SelectionArea(child: HtmlWidget(
                  snapshot.requireData, factoryBuilder: DocumentFactory.new, onTapUrl: _link,
                  customStylesBuilder: (element) => element.localName == 'a' && element.attributes.containsKey('href')
                      ? {'color': '#${(accent.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}', 'text-decoration': 'underline'}
                      : null,
                  textStyle: TextStyle(fontSize: 14, letterSpacing: 0, height: 1.35, color: secondary),
                ));
              },
            ),
          ),
        )),
      ]),
    ));
  }
}
