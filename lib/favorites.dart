import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'reader_theme.dart';

const _channel = MethodChannel('funread/favorites');

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> with TickerProviderStateMixin {
  TabController? _tabs;
  Map<dynamic, dynamic>? _config;
  Map<String, dynamic> _groups = {};
  List<String> _names = [];
  int _generation = 0;
  bool _failed = false;

  String label(String key) => _config!['labels'][key] as String;
  Color color(String key) => Color(_config![key] as int);

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      _config ??= (await _channel.invokeMapMethod('config'))!;
      final data = await _channel.invokeMethod<String>('all');
      final groups = await compute(favoriteGroups, data!);
      if (!mounted || generation != _generation) return;
      final names = groups.keys.toList();
      if (_tabs == null || !listEquals(names, _names)) {
        final old = _tabs?.index ?? 0;
        final index = _names.isEmpty ? -1 : names.indexOf(_names[old]);
        _tabs?.dispose();
        _tabs = TabController(
          length: names.length,
          vsync: this,
          initialIndex: index >= 0 ? index : old < names.length ? old : 0,
        );
      }
      setState(() {
        _groups = groups;
        _names = names;
        _failed = false;
      });
    } on Exception {
      if (mounted && generation == _generation) setState(() => _failed = true);
    }
  }

  Future<void> _invoke(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? error.code)),
        );
      }
    }
  }

  Future<void> _remove(String action, [Map<String, dynamic>? item]) async {
    if (_names.isEmpty && action == 'deleteGroup') return;
    final current = _names.isEmpty ? null : _names[_tabs!.index];
    final target = switch (action) {
      'delete' => '<${item!['title']}>',
      'deleteGroup' => '<$current>${label('group')}',
      _ => '<${label('all')}>${label('favorite')}',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label('prompt')),
        content: Text('${label('confirm')}\n$target'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _invoke(action, action == 'deleteGroup' ? current : item);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(body: Center(child: IconButton(
        tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
        icon: const Icon(Icons.refresh), onPressed: _load,
      )));
    }
    if (_tabs == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final background = color('background');
    return ReaderTheme(
      config: _config!,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          leading: const BackButton(onPressed: SystemNavigator.pop),
          title: Text(label('title')),
          actions: [
            PopupMenuButton<int>(
              icon: _config!['groupIcon'] == null ? const Icon(Icons.groups)
                  : ImageIcon(MemoryImage(_config!['groupIcon'])), tooltip: label('group'),
              onSelected: (index) => _tabs!.animateTo(index),
              itemBuilder: (_) => [
                for (final (i, name) in _names.indexed)
                  PopupMenuItem(value: i, child: Text(name)),
              ],
            ),
            SizedBox(width: 40, child: PopupMenuButton<String>(
              onSelected: _remove,
              itemBuilder: (_) => [
                for (final key in ['deleteGroup', 'deleteAll'])
                  PopupMenuItem(value: key, child: Text(label(key))),
              ],
            )),
          ],
        ),
        body: SafeArea(top: false, child: Column(children: [
          if (_names.length > 1)
            TabBar(
              controller: _tabs,
              isScrollable: true,
              labelColor: color('text'),
              indicatorColor: color('accent'),
              tabs: [for (final name in _names) Tab(text: name)],
            ),
          Expanded(child: TabBarView(controller: _tabs, children: [
            for (final name in _names)
              ListView.builder(
                key: PageStorageKey(name),
                itemCount: _groups[name].length,
                itemBuilder: (context, i) => Column(children: [
                  _article(_groups[name][i]),
                  const ReaderDivider(),
                ]),
              ),
          ])),
        ])),
      ),
    );
  }

  Widget _article(Map<String, dynamic> item) {
    final image = item['image'] as String?;
    return InkWell(
      onTap: () => _invoke('open', item),
      onLongPress: () => _remove('delete', item),
      child: SizedBox(height: 100, child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 17),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(item['title'], maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color('text')))),
            Text(item['pubDate'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: color('secondary'))),
          ])),
          if (image != null && image.trim().isNotEmpty)
            _Cover(key: ValueKey((item['origin'], item['link'], image)), item: item, label: label('cover')),
        ]),
      )),
    );
  }
}

class _Cover extends StatefulWidget {
  const _Cover({super.key, required this.item, required this.label});
  final Map<String, dynamic> item;
  final String label;
  @override
  State<_Cover> createState() => _CoverState();
}

class _CoverState extends State<_Cover> {
  late final image = _channel.invokeMethod<Uint8List>('image', widget.item);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: image,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Image.memory(bytes, width: 94, height: 68, fit: BoxFit.cover, semanticLabel: widget.label),
      );
    },
  );
}

class FavoriteEditorPanel extends StatefulWidget {
  const FavoriteEditorPanel({super.key});

  @override
  State<FavoriteEditorPanel> createState() => _FavoriteEditorState();
}

class _FavoriteEditorState extends State<FavoriteEditorPanel> {
  static const _editor = MethodChannel('funread/favoriteEditor');
  final _draft = <String, String>{};
  Map? _config;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _action('config');
  }

  Future<void> _action(String method) async {
    if (_busy) return;
    _busy = true;
    try {
      if (method == 'config') {
        final config = (await _editor.invokeMapMethod('config'))!;
        if (!mounted) return;
        setState(() {
          _config = config;
          _draft['title'] = config['title'];
          _draft['group'] = config['group'];
          _busy = false;
          _error = null;
        });
      } else {
        await _editor.invokeMethod<void>(method, method == 'save' ? favoriteEdit(_config!, _draft) : null);
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: () => _action('config'), child: Text(_error!))));
    }
    final labels = config['labels'];
    final accent = Color(config['accent']);
    Widget button(String key) => Semantics(button: true, child: InkWell(
      onTap: () => _action(key == 'ok' ? 'save' : key),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(labels[key],
        style: TextStyle(color: accent, fontSize: 14, height: 1.4, letterSpacing: 0))),
    ));
    return ReaderTheme(config: config, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _action('cancel'))),
      Padding(padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16), child: Center(
        child: Material(color: Color(config['card']), borderRadius: BorderRadius.circular(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: kToolbarHeight, child: AppBar(primary: false, elevation: 0,
              automaticallyImplyLeading: false, title: Text(labels['favorite']))),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(children: [
              for (final key in ['title', 'group'])
                Padding(padding: const EdgeInsets.only(top: 3), child: TextFormField(
                  initialValue: _draft[key], maxLines: null,
                  cursorColor: accent, style: TextStyle(fontSize: 18, color: Color(config['text'])),
                  decoration: ruleInput(labels[key == 'group' ? 'groupName' : key], accent),
                  onChanged: (value) => _draft[key] = value,
                )),
              if (_error != null) Text(_error!),
            ]))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: SizedBox(
              width: double.infinity, child: Wrap(alignment: WrapAlignment.spaceBetween, children: [
                button('delete'), Wrap(children: [button('cancel'), button('ok')]),
              ]),
            )),
          ]),
        ),
      )),
    ]));
  }
}
