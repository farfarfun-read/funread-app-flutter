import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'selection_bar.dart';

class ImportFilesPanel extends StatefulWidget {
  const ImportFilesPanel({super.key});

  @override
  State<ImportFilesPanel> createState() => _ImportFilesState();
}

class _ImportFilesState extends State<ImportFilesPanel> {
  static const _channel = MethodChannel('funread/importFiles');
  final _search = TextEditingController();
  Map _state = {};
  Map? _config;
  String? _error;
  List<Map> _rows = [];
  Map? _selection;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if ((call.method == 'rows' || call.method == 'checked') &&
          call.arguments['revision'] < (_selection?['revision'] ?? 0)) {
        return;
      }
      if (call.method == 'state') {
        setState(() => _state = call.arguments);
      } else if (call.method == 'rows') {
        setState(() {
          _selection = call.arguments;
          _rows = List<Map>.from(call.arguments['items']);
        });
      } else if (call.method == 'checked') {
        final selected = Set<int>.from(call.arguments['indices']);
        setState(() {
          _selection = call.arguments;
          for (var i = 0; i < _rows.length; i++) {
            _rows[i]['checked'] = selected.contains(i);
          }
        });
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
      await _channel.invokeMethod('ready');
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final onAccent = readerBrightness(accent) == Brightness.dark ? Colors.white : Colors.black;
    final text = Color(config['text']);
    final selection = _selection;
    final revision = selection?['revision'];
    Widget row(BuildContext context, int index) {
      final item = _rows[index];
      final String? icon = item['folder'] ? 'folder' : item['book'] ? 'book' : null;
      void send(String action) => _channel.invokeMethod(action, {'revision': revision, 'index': index});
      final name = Text(item['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 16));
      return MergeSemantics(child: InkWell(
        onTap: () => send('tap'),
        onLongPress: item['reimport'] == true ? () => send('hold') : null,
        child: Row(children: [
          SizedBox.square(dimension: 60, child: icon != null
            ? Center(child: ImageIcon(MemoryImage(config[icon]), color: text))
            : Checkbox(value: item['checked'], activeColor: accent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                onChanged: (_) => send('tap'))),
          Expanded(child: item['folder'] ? name : Column(
            crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(height: 25, child: Align(alignment: AlignmentDirectional.centerStart, child: name)),
              SizedBox(height: 25, child: Row(children: [
                Container(constraints: const BoxConstraints(maxWidth: 50),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                  child: Text(item['type'], maxLines: 1, overflow: TextOverflow.clip,
                    style: TextStyle(color: onAccent, height: 1.36))),
                const SizedBox(width: 15),
                Text(item['size'], maxLines: 1),
                const SizedBox(width: 15),
                Expanded(child: Text(item['date'], maxLines: 1, overflow: TextOverflow.clip)),
              ])),
            ],
          )),
        ]),
      ));
    }
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      textStyle: TextStyle(fontSize: 14, color: Color(config['secondary'])),
      child: Column(children: [
        SizedBox(height: kToolbarHeight + MediaQuery.paddingOf(context).top, child: _header(config)),
        _path(config),
        SizedBox(height: 2, child: _state['loading'] == true ? LinearProgressIndicator(color: accent) : null),
        Expanded(child: _state['empty'] == true
          ? Center(child: SingleChildScrollView(padding: const EdgeInsets.all(16),
              child: Text(config['empty'], textAlign: TextAlign.center)))
          : Scrollbar(child: ListView.builder(padding: EdgeInsets.zero, itemExtent: 60,
          itemCount: _rows.length, itemBuilder: row))),
        if (selection != null) ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
          child: SingleChildScrollView(primary: false, child: _actions(config, selection))),
      ])));
  }

  Widget _header(Map config) {
    final labels = config['labels'];
    void action(int id) => _channel.invokeMethod('item', id);
    return AppBar(
      titleSpacing: 0,
      leading: BackButton(onPressed: () => _channel.invokeMethod('back')),
      title: ReaderSearchField(config: config, controller: _search,
        onChanged: (value) => _channel.invokeMethod('filter', value)),
      actions: [
        IconButton(tooltip: config['actionLabel'], icon: ImageIcon(MemoryImage(config['actionIcon'])),
          onPressed: () => action(config['primaryAction'])),
        PopupMenuButton<int>(
          tooltip: labels['sort'], icon: ImageIcon(MemoryImage(config['sortIcon'])), onSelected: action,
          itemBuilder: (_) => [for (final item in Map<int, String>.from(config['sortActions']).entries)
            CheckedPopupMenuItem(value: item.key, checked: item.key == _state['sort'], child: Text(item.value))],
        ),
        PopupMenuButton<int>(
          tooltip: labels['overflow'], onSelected: action,
          itemBuilder: (_) => [for (final item in Map<int, String>.from(config['actions']).entries)
            PopupMenuItem(value: item.key, child: Text(item.value))],
        ),
      ],
    );
  }

  Widget _path(Map config) {
    final enabled = _state['parent'] == true;
    final color = Color(enabled ? config['accent'] : config['disabled']);
    return Padding(padding: const EdgeInsetsDirectional.only(start: 8, end: 12), child: Row(children: [
      Expanded(child: Text(_state['path'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13))),
      TextButton(
        onPressed: enabled ? () => _channel.invokeMethod('parent') : null,
        style: TextButton.styleFrom(minimumSize: const Size(0, 43), tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero),
        child: Container(padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(border: Border.all(color: color, width: .5), borderRadius: BorderRadius.circular(5)),
          child: Text(config['labels']['parent'], style: TextStyle(color: color, fontWeight: FontWeight.w800))),
      ),
    ]));
  }

  Widget _actions(Map config, Map selection) {
    final labels = config['labels'];
    final revision = selection['revision'];
    return SelectionBar(config: config, selection: selection, mainLabel: labels['add'],
      menu: {if (config['local']) 0: labels['delete']},
      send: (action) => _channel.invokeMethod(action == 'main' ? 'add' : action, {
        'revision': revision, if (action == 'all') 'value': !selection['all'],
      }),
      onMenu: (_, opened) => _channel.invokeMethod('delete', {'revision': opened}),
    );
  }
}
