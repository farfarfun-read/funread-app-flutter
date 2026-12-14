import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ImportFilesPanel extends StatefulWidget {
  const ImportFilesPanel({super.key});

  @override
  State<ImportFilesPanel> createState() => _ImportFilesState();
}

class _ImportFilesState extends State<ImportFilesPanel> {
  static const _channel = MethodChannel('funread/importFiles');
  Map? _config;
  String? _error;
  List<Map> _rows = [];
  Map? _selection;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') {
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final onAccent = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black;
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
        Expanded(child: Scrollbar(child: ListView.builder(padding: EdgeInsets.zero, itemExtent: 60,
          itemCount: _rows.length, itemBuilder: row))),
        if (selection != null) ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
          child: SingleChildScrollView(primary: false, child: _actions(config, selection))),
      ])));
  }

  Widget _actions(Map config, Map selection) {
    final labels = config['labels'];
    final bool enabled = selection['enabled'];
    final bool all = selection['all'];
    final bool local = config['local'];
    final accent = Color(config['accent']);
    final text = Color(config['bottomText']);
    final disabled = Color(config['disabled']);
    final revision = selection['revision'];
    void send(String action) => _channel.invokeMethod(action, {
      'revision': revision, if (action == 'all') 'value': !all,
    });
    return Material(color: Color(config['bottom']), elevation: (config['elevation'] as num).toDouble(),
      child: SafeArea(top: false, left: false, right: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: LayoutBuilder(builder: (context, constraints) {
          final available = constraints.maxWidth - (local ? 36 : 0);
          final stacked = available < 260;
          final width = available - (stacked ? 20 : 72);
          Widget action(String key, double fraction) => Padding(padding: const EdgeInsets.all(5),
            child: InkWell(onTap: enabled ? () => send(key) : null, child: Container(
              constraints: BoxConstraints(minWidth: 72, maxWidth: width * fraction < 72 ? 72 : width * fraction),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(3),
                border: Border.all(color: enabled ? accent : disabled)),
              child: Text(labels[key], textAlign: TextAlign.center, style: TextStyle(
                fontSize: 14, height: 1.22, color: enabled ? accent : disabled)),
            )));
          final count = MergeSemantics(child: InkWell(onTap: () => send('all'),
              child: Row(children: [
                SizedBox(width: 32, child: Checkbox(value: all, activeColor: accent,
                  onChanged: (_) => send('all'))),
                Expanded(child: Padding(padding: const EdgeInsets.all(5),
                  child: Text(selection['count'], style: TextStyle(color: text, fontSize: 14, height: 1.15)))),
              ])));
          final buttons = [
            action('inverse', .38),
            action('add', .62),
            if (local) SizedBox.square(dimension: 36, child: PopupMenuButton<int>(
              enabled: enabled, tooltip: labels['more'], padding: EdgeInsets.zero,
              icon: Icon(Icons.more_vert, color: enabled ? text : disabled),
              itemBuilder: (_) => [PopupMenuItem(value: revision, child: Text(labels['delete']))],
              onSelected: (id) => _channel.invokeMethod('delete', {'revision': id}),
            )),
          ];
          if (stacked) return Column(children: [count, Wrap(children: buttons)]);
          return Row(children: [Expanded(child: count), ...buttons]);
        }),
      )));
  }
}
