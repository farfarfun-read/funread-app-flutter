import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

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
      switch (call.method) {
        case 'suggest':
          _suggest(call.arguments);
        case 'scopeChanged':
          if (!_help) _submit();
        case 'intent':
          _intent(call.arguments);
        case 'status':
          setState(() {
            _loading = call.arguments['loading'];
            _more = call.arguments['more'];
          });
        case 'results':
          final rows = call.arguments as List;
          if (rows.firstOrNull?['key'] != _results.firstOrNull?['key'] && _scroll.hasClients) {
            _scroll.jumpTo(0);
          }
          setState(() => _results = rows);
        case 'empty':
          final precise = call.arguments['precision'] as bool;
          final action = precise ? '关闭精准搜索' : '切换到全部分组';
          if (await _confirm('搜索结果为空', '${call.arguments['scope']}分组搜索结果为空，是否$action？')) {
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
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      _failed = false;
      _config = config;
      _precise = config['precision'];
      final suggestions = (await _channel.invokeMapMethod('ready'))!;
      if (!mounted) return;
      _suggest(suggestions);
      _intent(config['key']);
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
    try {
      return await _channel.invokeMethod(method, value);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
      }
      return null;
    }
  }

  void _intent(String key) {
    if (key.trim().isEmpty) {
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
      _input.text = key;
      _type(key);
      _submit();
    }
  }

  void _type(String text) {
    setState(() {
      _help = true;
      _more = false;
    });
    _send('query', text);
  }

  void _submit() {
    final key = _input.text.trim();
    if (key.isEmpty) return;
    _focus.unfocus();
    setState(() {
      _help = false;
      _more = false;
      _results = [];
    });
    _send('submit', key);
  }

  void _next() {
    setState(() => _more = false);
    _send('next');
  }

  Future<void> _historyTap(String word) async {
    final before = _input.text;
    final submit = before == word || await _send('hasLocal', word) == false;
    if (!mounted || before != _input.text) return;
    _input.text = word;
    _type(word);
    if (submit) _submit();
  }

  Future<void> _precision(bool checked) async {
    await _send('precision', checked);
    if (!mounted) return;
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
    final data = await _send('menu');
    if (!mounted || data == null) return;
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
    if (action == null || !mounted) return;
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
    final fg = ThemeData.estimateBrightnessForColor(primary) == Brightness.dark ? Colors.white : Colors.black87;
    final dark = ThemeData.estimateBrightnessForColor(background) == Brightness.dark;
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
            backgroundColor: primary, foregroundColor: fg, leading: BackButton(onPressed: _back),
            titleSpacing: 0,
            title: Container(
              height: 30, padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
              decoration: BoxDecoration(color: shade, borderRadius: BorderRadius.circular(35),
                border: Border.all(color: shade, width: .5)),
              child: Row(children: [
                Expanded(child: TextField(
                  focusNode: _focus, controller: _input, textInputAction: TextInputAction.search,
                  onChanged: _type, onSubmitted: (_) => _submit(),
                  style: TextStyle(fontSize: 14, color: fg),
                  cursorColor: fg, cursorWidth: 1,
                  decoration: InputDecoration(
                    isCollapsed: true, border: InputBorder.none,
                    hint: Row(children: [
                      const SizedBox(width: 3),
                      const Icon(Icons.search, size: 14, color: Color(0xffc0c0c0)),
                      const SizedBox(width: 3),
                      Expanded(child: Text(label('hint'), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: fg.withValues(alpha: .65)))),
                      const SizedBox(width: 20),
                    ]),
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
                  icon: Icon(Icons.close, color: fg, size: 18),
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
                return SearchResultTile(book: book, config: _config!, onTap: () => _send('open', book['key']));
              },
            )),
          ])),
          floatingActionButton: _help || !(_loading || _more) ? null : FloatingActionButton(
            mini: true,
            backgroundColor: color('accent'),
            onPressed: _loading ? () => _send('stop') : _next,
            child: Icon(_loading ? Icons.stop : Icons.play_arrow),
          ),
        ),
      ),
    );
  }

  Widget _suggestions() {
    final dark = ThemeData.estimateBrightnessForColor(color('background')) == Brightness.dark;
    Widget word(String text, VoidCallback tap, [VoidCallback? remove]) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: dark ? const Color(0x634d4d4d) : const Color(0x63acacac), borderRadius: BorderRadius.circular(16),
        child: InkWell(onTap: tap, onLongPress: remove,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color('text'), height: 1.36)))),
      ),
    );
    Widget heading(String key) => Padding(padding: const EdgeInsets.all(6),
      child: Text(label(key), style: TextStyle(color: color('secondary'), height: 1.36)));
    return ListView(padding: EdgeInsets.zero, children: [
      if (_books.isNotEmpty) ...[
        heading('shelf'),
        Wrap(children: [
          for (final book in _books) word(book['name'], () => _send('local', book['key'])),
        ]),
      ],
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        heading('history'),
        if (_history.isNotEmpty) InkWell(onTap: () async {
          if (await _confirm(label('prompt'), label('confirm'))) await _send('clear');
        }, child: heading('clear')),
      ]),
      Wrap(children: [
        for (final key in _history) word(key, () => _historyTap(key), () => _send('delete', key)),
      ]),
    ]);
  }

}

class SearchResultTile extends StatelessWidget {
  const SearchResultTile({super.key, required this.book, required this.config, required this.onTap});
  final Map book;
  final Map config;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color color(String key) => Color(config[key]);
    final style = TextStyle(color: color('secondary'), fontSize: 13);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 80, height: 112, child: Stack(fit: StackFit.expand, children: [
            IgnorePointer(child: AndroidView(
              key: ValueKey((book['key'], book['cover'], book['origin'], book['wifi'])),
              viewType: 'funread/cover', creationParamsCodec: const StandardMessageCodec(),
              creationParams: {for (final key in ['cover', 'name', 'author', 'wifi', 'origin']) key: book[key]},
            )),
            if (book['inShelf'] == true)
              Align(alignment: AlignmentDirectional.topEnd, child: Icon(Icons.bookmark, color: color('accent'))),
          ])),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
            Row(children: [
              Expanded(child: Text(book['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color('text'), fontSize: 16))),
              if (book['count'] != null) Text('${book['count']}', style: TextStyle(color: color('accent'))),
            ]),
            Text(book['by'], maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            if (book['kinds'].isNotEmpty)
              Text(book['kinds'].join('  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            if (book['latest'] != null)
              Text(book['latest'], style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(book['intro'], style: style, maxLines: 2, overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ),
    );
  }
}
