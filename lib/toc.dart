import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bookmarks.dart';
import 'chapters.dart';
import 'reader_theme.dart';

class TocScreen extends StatefulWidget {
  const TocScreen({super.key});

  @override
  State<TocScreen> createState() => _TocScreenState();
}

class _TocScreenState extends State<TocScreen> with SingleTickerProviderStateMixin {
  static const _channel = MethodChannel('funread/toc');
  late final _tabs = TabController(length: 2, vsync: this);
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _bookmarks = false;
  bool _searching = false;
  Map? _config;
  Map _settings = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (_bookmarks == (_tabs.index == 1)) return;
      if (_searching) _closeSearch();
      setState(() => _bookmarks = _tabs.index == 1);
    });
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'settings') setState(() => _settings = call.arguments);
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _tabs.dispose();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      final settings = await _channel.invokeMapMethod('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _settings = settings!;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _action(String action, [Object? data]) async {
    try {
      final settings = await _channel.invokeMapMethod(action, data);
      if (mounted && settings != null && (action == 'words' || action == 'replace')) {
        setState(() => _settings = settings);
      }
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  void _search(String query) => _action('search', {'query': query, 'bookmarks': _bookmarks});

  void _closeSearch() {
    if (_query.text.isNotEmpty) _search('');
    _query.clear();
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_error != null) {
      return Material(child: Center(child: IconButton(
        icon: const Icon(Icons.refresh), tooltip: _error, onPressed: _load,
      )));
    }
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final actions = [
      if (_bookmarks) ...['export', 'markdown'] else ...[
        if (_settings['localTxt'] == true) ...['rule', 'split'],
        'reverse', 'replace', 'words',
      ],
      'log',
    ];
    final foreground = readerBrightness(Color(config['primary'])) == Brightness.dark
        ? Colors.white : Colors.black87;
    return ReaderTheme(config: config, child: PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _searching) _closeSearch();
      },
      child: Scaffold(
        backgroundColor: Color(config['background']),
        appBar: AppBar(
          leadingWidth: 48, titleSpacing: 0,
          leading: BackButton(onPressed: _searching ? _closeSearch : () => _action('back')),
          title: _searching
              ? ReaderSearchField(config: config, controller: _query, focusNode: _focus,
                  hint: labels['search'], onChanged: _search)
              : TabBar(
                  controller: _tabs, labelColor: foreground, unselectedLabelColor: foreground.withValues(alpha: .7),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  indicatorColor: Color(config['accent']), indicatorSize: TabBarIndicatorSize.label,
                  tabs: [for (final key in ['chapters', 'bookmarks']) Tab(
                    child: Text(labels[key], maxLines: 1, overflow: TextOverflow.ellipsis),
                  )],
                ),
          actions: [
            if (!_searching) IconButton(
              icon: const Icon(Icons.search), tooltip: labels['search'],
              onPressed: () {
                setState(() => _searching = true);
                _focus.requestFocus();
              },
            ),
            PopupMenuButton<String>(
              tooltip: labels['more'], onSelected: _action,
              itemBuilder: (_) => [
                for (final key in actions)
                  if (_settings[key] is bool)
                    CheckedPopupMenuItem(value: key, checked: _settings[key], child: Text(labels[key]))
                  else
                    PopupMenuItem(value: key, child: Text(labels[key])),
              ],
            ),
          ],
        ),
        body: TabBarView(controller: _tabs, children: const [
          ChapterListScreen(), BookmarksScreen(singleBook: true),
        ]),
      ),
    ));
  }
}
