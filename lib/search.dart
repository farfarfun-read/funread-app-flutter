import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'book_info.dart' show BookLabels, bookSecondary;
import 'reader_theme.dart';
import 'reader_cover.dart';

const _channel = MethodChannel('funread/search');

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Map? _config;
  List _results = [];
  List _books = [];
  List _history = [];
  bool _help = true;
  bool _loading = false;
  bool _more = false;
  bool _precise = false;
  bool _failed = false;
  int _request = 0;
  int _historyTapId = 0;

  String label(String key) => _config!['labels'][key] as String;
  Color color(String key) => Color(_config![key] as int);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!mounted) return;
      setState(() {
        if (_focus.hasFocus) {
          _help = !_loading;
        } else if (_loading || (_results.isNotEmpty && _input.text.trim().isNotEmpty)) {
          _help = false;
        }
      });
    });
    _scroll.addListener(() {
      if (!_loading && _more && _scroll.position.atEdge && _scroll.offset > 0) _next();
    });
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'intent') {
        _intent(call.arguments);
        return;
      }
      final request = _request;
      if (call.arguments['request'] != request) return;
      switch (call.method) {
        case 'suggest':
          _suggest(call.arguments);
        case 'scopeChanged':
          if (_help) {
            _type(_input.text);
          } else {
            _submit();
          }
        case 'status':
          setState(() {
            _loading = call.arguments['loading'];
            _more = call.arguments['more'];
          });
        case 'results':
          final rows = call.arguments['items'] as List;
          if (rows.firstOrNull?['key'] != _results.firstOrNull?['key'] && _scroll.hasClients) {
            _scroll.jumpTo(0);
          }
          setState(() => _results = rows);
        case 'empty':
          final precise = call.arguments['precision'] as bool;
          final action = precise ? '关闭精准搜索' : '切换到全部分组';
          if (await _confirm('搜索结果为空', '${call.arguments['scope']}分组搜索结果为空，是否$action？')) {
            if (request != _request) return;
            if (precise) {
              await _precision(false);
            } else {
              await _send('add', '');
            }
          }
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await coverListConfig(_channel);
      if (!mounted) return;
      _failed = false;
      _config = config;
      _precise = config['precision'];
      final request = _request;
      final suggestions = (await _channel.invokeMapMethod('ready'))!;
      if (!mounted || request != _request) return;
      _suggest(suggestions);
      _intent(suggestions['key'] ?? config['key'], initial: true);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _focus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _suggest(Map data) {
    setState(() {
      _history = data['history'];
      _books = data['books'];
    });
  }

  Future<dynamic> _send(String method, [Object? value]) async {
    final request = _request;
    try {
      return await _channel.invokeMethod(method, value);
    } on PlatformException catch (error) {
      if (mounted && request == _request) {
        if (method == 'submit' || method == 'next') setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
      }
      return null;
    }
  }

  void _intent(String key, {bool initial = false}) {
    _input.text = key;
    if (key.trim().isEmpty) {
      if (!initial) _type('');
      // Attach the editor first, then show the IME once its input connection is live.
      void focus() {
        if (!mounted || !_help) return;
        _focus.requestFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _focus.hasFocus) _send('keyboard');
        });
      }
      if (_focus.context == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => focus());
      } else {
        focus();
      }
    } else {
      _submit();
    }
  }

  void _type(String text) {
    setState(() {
      _help = true;
      _loading = false;
      _more = false;
      _books = [];
      _history = [];
      _results = [];
    });
    _send('query', {'key': text, 'request': ++_request});
  }

  void _submit() {
    final key = _input.text.trim();
    if (key.isEmpty) return;
    _focus.unfocus();
    setState(() {
      _help = false;
      _loading = true;
      _more = false;
      _books = [];
      _history = [];
      _results = [];
    });
    _send('submit', {'key': key, 'request': ++_request});
  }

  void _next() {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _more = false;
    });
    _send('next', _request);
  }

  void _stop() {
    setState(() {
      _loading = false;
      _more = false;
    });
    _send('stop', {'key': _input.text, 'request': ++_request});
  }

  Future<void> _historyTap(String word) async {
    final request = _request;
    final tap = ++_historyTapId;
    final submit = _input.text == word || await _send('hasLocal', word) == false;
    if (!mounted || request != _request || tap != _historyTapId) return;
    _input.text = word;
    if (submit) {
      _submit();
    } else {
      _type(word);
    }
  }

  Future<void> _precision(bool checked) async {
    final request = _request;
    await _send('precision', checked);
    if (!mounted || request != _request) return;
    setState(() => _precise = checked);
    _submit();
  }

  Future<bool> _confirm(String title, String message) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title), content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
        ],
      ),
    );
    return mounted && yes == true;
  }

  Future<void> _menu() async {
    final request = _request;
    final data = await _send('menu');
    if (!mounted || request != _request || data == null) return;
    final selected = List<String>.from(data['selected']);
    final groups = List<String>.from(data['groups']);
    final action = await showMenu<(String, String?)>(
      context: context,
      position: RelativeRect.fromLTRB(MediaQuery.sizeOf(context).width - 48,
        MediaQuery.paddingOf(context).top + 8, 8, 0),
      items: [
        CheckedPopupMenuItem(value: ('precision', null), checked: _precise, child: Text(label('precision'))),
        for (final key in ['sources', 'scope']) PopupMenuItem(value: (key, null), child: Text(label(key))),
        for (final group in selected)
          CheckedPopupMenuItem(value: ('remove', group), checked: true, child: Text(group)),
        CheckedPopupMenuItem(value: ('add', ''), checked: selected.isEmpty, child: Text(label('all'))),
        for (final group in groups.where((group) => !selected.contains(group)))
          CheckedPopupMenuItem(value: ('add', group), child: Text(group)),
        PopupMenuItem(value: ('log', null), child: Text(label('log'))),
      ],
    );
    if (action == null || !mounted || request != _request) return;
    if (action.$1 == 'precision') {
      await _precision(!_precise);
    } else {
      await _send(action.$1, action.$2);
    }
  }

  void _back() {
    if (_focus.hasFocus) {
      _focus.unfocus();
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_config == null || _failed) {
      return Scaffold(body: Center(child: _failed
          ? IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator()));
    }
    final background = color('background');
    final primary = color('primary');
    final fg = readerBrightness(primary) == Brightness.dark ? Colors.white : Colors.black87;
    final dark = readerBrightness(background) == Brightness.dark;
    final shade = dark ? const Color(0x10ffffff) : const Color(0x10000000);
    return PopScope(
      canPop: !_focus.hasFocus,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _focus.unfocus();
      },
      child: ReaderTheme(
        config: _config!,
        child: Scaffold(
          backgroundColor: background,
          appBar: AppBar(
            backgroundColor: primary, foregroundColor: fg,
            iconTheme: IconThemeData(color: fg.withValues(alpha: .7)), leading: BackButton(onPressed: _back),
            titleSpacing: 0,
            title: Container(
              height: 30, padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
              decoration: BoxDecoration(color: shade, borderRadius: BorderRadius.circular(35),
                border: Border.all(color: shade, width: .5)),
              child: Row(children: [
                Expanded(child: TextField(
                  focusNode: _focus, controller: _input, textInputAction: TextInputAction.search,
                  onChanged: _type, onSubmitted: (_) => _submit(),
                  style: TextStyle(fontSize: 14, color: fg, letterSpacing: 0),
                  cursorColor: fg, cursorWidth: 1,
                  decoration: InputDecoration(
                    isCollapsed: true, border: InputBorder.none,
                    hint: ReaderSearchHint(label: label('hint'), foreground: fg),
                  ),
                )),
                if (_input.text.isNotEmpty) IconButton(
                  tooltip: label('clear'), padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 32),
                  onPressed: () {
                    _input.clear();
                    _focus.requestFocus();
                    _type('');
                  },
                  icon: Icon(Icons.close, color: fg, size: 24),
                ),
                if (_focus.hasFocus) IconButton(
                  tooltip: label('search'), padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 48),
                  onPressed: _submit, icon: Icon(Icons.chevron_right, color: fg)),
              ]),
            ),
            actions: [
              IconButton(onPressed: _menu, icon: const Icon(Icons.more_vert),
                constraints: const BoxConstraints.tightFor(width: 40),
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip),
            ],
          ),
          body: SafeArea(top: false, child: Column(children: [
            if (_loading) LinearProgressIndicator(minHeight: 2, color: color('accent')),
            Expanded(child: _help ? _suggestions() : ListView.builder(
              controller: _scroll, itemCount: _results.length, itemBuilder: (_, i) {
                final book = _results[i];
                return SearchResultTile(cover: ReaderCover.row(_channel, _config!, book), book: book, config: _config!, onTap: () => _send('open', book['key']));
              },
            )),
          ])),
          floatingActionButton: _help || !(_loading || _more) ? null : FloatingActionButton(
            mini: true,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: color('accent'),
            onPressed: _loading ? _stop : _next,
            child: Icon(_loading ? Icons.stop : Icons.play_arrow),
          ),
        ),
      ),
    );
  }

  Widget _suggestions() => SearchSuggestions(
    config: _config!, books: _books, history: _history,
    open: (book) => _send('local', book['key']), search: _historyTap,
    remove: (key) => _send('delete', key),
    clear: () async {
      if (await _confirm(label('prompt'), label('confirm'))) await _send('clear');
    },
  );
}

class SearchSuggestions extends StatelessWidget {
  const SearchSuggestions({super.key, required this.config, required this.books, required this.history,
    required this.open, required this.search, required this.clear, this.remove});

  final Map config;
  final List books, history;
  final ValueChanged<Map> open;
  final ValueChanged<String> search;
  final ValueChanged<String>? remove;
  final VoidCallback clear;

  @override
  Widget build(BuildContext context) {
    Color color(String key) => Color(config[key]);
    String label(String key) => config['labels'][key];
    final dark = readerBrightness(color('background')) == Brightness.dark;
    Widget word(String text, VoidCallback tap, [VoidCallback? remove]) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: dark ? const Color(0x634d4d4d) : const Color(0x63acacac), borderRadius: BorderRadius.circular(16),
        child: InkWell(onTap: tap, onLongPress: remove,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 5.5, horizontal: 12),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color('text'), height: 1.36)))),
      ),
    );
    Widget heading(String key) => Padding(padding: const EdgeInsets.all(6),
      child: Text(label(key), style: TextStyle(color: color('secondary'), height: 1.36)));
    return ListView(padding: EdgeInsets.zero, children: [
      if (books.isNotEmpty) ...[
        heading('shelf'),
        Wrap(children: [
          for (final book in books) word(book['name'], () => open(book)),
        ]),
      ],
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        heading('history'),
        if (history.isNotEmpty) InkWell(onTap: clear, child: heading('clear')),
      ]),
      Wrap(children: [
        for (final key in history) word(key, () => search(key), remove == null ? null : () => remove!(key)),
      ]),
    ]);
  }

}

class SearchResultTile extends StatelessWidget {
  const SearchResultTile({super.key, required this.cover, required this.book, required this.config, required this.onTap});
  final Widget cover;
  final Map book;
  final Map config;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color color(String key) => Color(config[key]);
    final accent = color('accent');
    final summary = TextStyle(color: Color(config['summary'] ?? config['secondary']),
      fontSize: 12, height: 1.5, letterSpacing: 0);
    final latest = (book['latest'] ?? '').toString();
    final kinds = book['kinds'] as List;
    final lines = 4 - (latest.isEmpty ? 0 : 1) - (kinds.isEmpty ? 0 : 1);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 80, height: 112, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: cover)),
          const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 8),
                child: SizedBox.square(dimension: 8, child: book['inShelf'] == true
                    ? const Icon(Icons.circle, size: 8, color: Color(0xff43a047), semanticLabel: '已在书架') : null)),
              Expanded(child: Text(book['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color('text'), fontSize: 16, fontWeight: FontWeight.bold, height: 1.5, letterSpacing: 0))),
              if (book['count'] != null) Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(9)),
                child: Text('${book['count']}', textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, height: 16 / 11, letterSpacing: 0,
                    color: accent.computeLuminance() > .22 ? Colors.black : Colors.white)),
              ),
            ]),
            const SizedBox(height: 4),
            Padding(padding: EdgeInsets.only(right: book['count'] == null ? 0 : 28),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(book['by'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: bookSecondary(config), fontSize: 13, height: 1.5, letterSpacing: 0)),
                if (kinds.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 2),
                  child: BookLabels(kinds, accent)),
                if (latest.isNotEmpty) Text(latest, style: summary, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(book['intro'], style: summary, maxLines: lines, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ])),
        ]),
      ),
    );
  }
}
