import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chapters.dart';
import 'reader_theme.dart';

const _channel = MethodChannel('funread/changeSource');

class ChangeSourceResults extends StatefulWidget {
  const ChangeSourceResults({super.key});

  @override
  State<ChangeSourceResults> createState() => _ChangeSourceState();
}

class _ChangeSourceState extends State<ChangeSourceResults> {
  final _controller = ScrollController();
  Map? _config;
  Map _panel = {};
  bool _filtering = false;
  List<Map> _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') {
        final rows = List<Map>.from(call.arguments);
        final firstChanged = rows.isNotEmpty && _rows.isNotEmpty &&
            rows.first['url'] != _rows.first['url'] && rows.any((row) => row['url'] == _rows.first['url']);
        setState(() => _rows = rows);
        if (firstChanged) _scroll('top');
      } else if (call.method == 'dismissPicker' && mounted) {
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        } else if (_panel['toc']?['visible'] == true) {
          await _channel.invokeMethod<void>('hideChapters');
        }
      } else if (call.method == 'panel' && mounted) {
        setState(() => _panel = call.arguments);
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final rows = await _channel.invokeListMethod<Map>('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _rows = rows!;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _controller.dispose();
    super.dispose();
  }

  double _height(Map row) {
    final lines = 2 + (row['time'] == '' ? 0 : 1) + (row['words'] == '' ? 0 : 1);
    final line = (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble();
    return 20 + math.max(40.0, lines * line) + 1 / MediaQuery.devicePixelRatioOf(context);
  }

  void _scroll(String where) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final end = _controller.position.maxScrollExtent;
      double offset = where == 'bottom' ? end : 0;
      if (where == 'current') {
        final index = _rows.indexWhere((row) => row['current']);
        if (index < 0) return;
        offset = -60;
        for (final row in _rows.take(index)) {
          offset += _height(row);
        }
      }
      _controller.jumpTo(offset.clamp(0.0, end).toDouble());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _vote(Map row, int value) {
    final index = _rows.indexWhere((item) => item['url'] == row['url'] && item['source'] == row['source']);
    if (index < 0) return;
    final current = _rows[index];
    _act(current, 'score', current['score'] == value ? 0 : value);
  }

  Future<void> _act(Map row, String action, [int? score]) async {
    final previous = row['score'];
    if (score != null) setState(() => row['score'] = score);
    try {
      await _channel.invokeMethod<void>(action, {
        'url': row['url'], 'source': row['source'], 'score': ?score,
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (score != null && row['score'] == score) setState(() => row['score'] = previous);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  Future<void> _menu(BuildContext context, Map row) async {
    final box = context.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    await _channel.invokeMethod<void>('pickerOpened');
    if (!context.mounted) {
      await _channel.invokeMethod<void>('pickerClosed');
      return;
    }
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(box.localToGlobal(Offset(0, box.size.height),
        ancestor: overlay) & Size(box.size.width, 0), Offset.zero & overlay.size),
      items: [
        for (final key in ['top', 'bottom', 'edit', 'disable', 'delete'])
          PopupMenuItem(value: key, child: Text(_config!['labels'][key])),
      ],
    ).whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
    if (mounted && action != null) await _act(row, action);
  }

  Future<void> _command(String key, [String? value]) async {
    try {
      await _channel.invokeMethod<void>('command', {'key': key, 'value': ?value});
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _options({bool groups = false}) async {
    final labels = _config!['labels'];
    final names = List<String>.from(_panel['groups'] ?? const []);
    final group = names.contains(_panel['group']) ? _panel['group'] : '';
    final size = MediaQuery.sizeOf(context);
    await _channel.invokeMethod<void>('pickerOpened');
    String? choice;
    try {
      if (!mounted) return;
      choice = await showMenu<String>(
        context: context, position: RelativeRect.fromLTRB(size.width, 0, 0, size.height),
        items: groups ? [
          for (final name in ['', ...names])
            CheckedPopupMenuItem(value: name, checked: group == name,
              child: Text(name.isEmpty ? labels['all'] : name)),
        ] : [
          for (final key in ['manage', 'refreshList', 'checkAuthor', 'loadWords', 'loadInfo', 'loadToc'])
            if (_panel[key] is bool)
              CheckedPopupMenuItem(value: key, checked: _panel[key], child: Text(labels[key]))
            else
              PopupMenuItem(value: key, child: Text(labels[key])),
          PopupMenuItem(value: 'group', child: Text(group == '' || _config!['chapter']
              ? labels['group'] : "${labels['group']}($group)")),
          PopupMenuItem(value: 'close', child: Text(labels['close'])),
        ],
      );
    } finally {
      await _channel.invokeMethod<void>('pickerClosed');
    }
    if (choice == null || !mounted) return;
    if (groups) {
      await _command('group', choice);
    } else if (choice == 'group') {
      await _options(groups: true);
    } else {
      await _command(choice);
    }
  }

  Widget _toolbar(Map config) {
    final labels = config['labels'];
    final color = readerBrightness(Color(config['primary'])) == Brightness.light ? Colors.black87 : Colors.white;
    final running = _panel['searching'] == true;
    final action = running ? 'stop' : 'refresh';
    Widget icon(String key, VoidCallback tap) => IconButton(tooltip: labels[key], onPressed: tap,
      icon: ImageIcon(MemoryImage(config[key]), color: color));
    Widget title(String text, double size) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: size, fontWeight: size == 20 ? FontWeight.w500 : FontWeight.normal));
    return Material(color: Color(config['primary']), elevation: (config['elevation'] ?? 0).toDouble(),
      child: SizedBox(height: kToolbarHeight, child: Row(children: [
        if (_filtering) ...[
          IconButton(tooltip: labels['close'], icon: Icon(Icons.close, color: color), onPressed: () {
            setState(() => _filtering = false);
            _command('screen', '');
          }),
          Expanded(child: TextField(autofocus: true, style: TextStyle(color: color),
            decoration: InputDecoration(hintText: labels['screen'], hintStyle: TextStyle(color: color)),
            onChanged: (text) => _command('screen', text))),
        ] else ...[
          if (!config['chapter']) BackButton(color: color, onPressed: () => _command('close'))
          else const SizedBox(width: 16),
          Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(config['title'], 20),
              if (!config['chapter'] && config['author'] != '') title(config['author'], 14),
            ])),
          icon('screen', () => setState(() => _filtering = true)),
        ],
        icon(action, () => _command('startStop')),
        IconButton(tooltip: labels['more'], icon: Icon(Icons.more_vert, color: color), onPressed: () => _options()),
      ])));
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (config == null) return const SizedBox.shrink();
    final text = Color(config['text']);
    final Map? toc = _panel['toc'];
    Widget arrow(String key, IconData icon, String target) => SizedBox.square(dimension: 36,
      child: IconButton(padding: EdgeInsets.zero, tooltip: config['labels'][key],
        icon: Icon(icon, color: text), onPressed: () => _scroll(target)));
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      body: Stack(children: [Column(children: [
        _toolbar(config),
        SizedBox(height: 2, child: _panel['searching'] == true ? const LinearProgressIndicator() : null),
        Expanded(child: Scrollbar(controller: _controller, interactive: true, child: ListView.builder(
          padding: EdgeInsets.zero, controller: _controller, itemCount: _rows.length,
          itemExtentBuilder: (i, _) => _height(_rows[i]),
          itemBuilder: (_, i) => Builder(builder: (context) => _item(context, _rows[i], config)),
        ))),
        SizedBox(height: 36, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Expanded(child: InkWell(onTap: () => _scroll('current'), child: Container(
              alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(_panel['progress'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: text, fontSize: 12))))),
            arrow('up', Icons.arrow_drop_up, 'top'), arrow('down', Icons.arrow_drop_down, 'bottom'),
          ]))),
      ]),
        if (toc != null && toc['visible'] == true)
          Positioned.fill(top: kToolbarHeight, child: Material(color: Color(config['background']),
            child: Column(children: [
              Material(color: Color(config['background']), elevation: 4, child: Tooltip(
                message: config['labels']['hide'], child: InkWell(
                  onTap: () => _channel.invokeMethod<void>('hideChapters'),
                  child: SizedBox(height: 36, width: double.infinity,
                    child: Icon(Icons.keyboard_arrow_down, color: text))))),
              Expanded(child: Stack(fit: StackFit.expand, children: [
                ChapterListScreen(key: ValueKey(toc['generation'])),
                if (toc['busy'] == true) const AbsorbPointer(child: Center(child: CircularProgressIndicator())),
              ])),
            ]))),
      ]),
    ));
  }

  Widget _item(BuildContext context, Map row, Map config) {
    final int score = row['score'];
    final bool current = row['current'];
    final text = Color(config['text']);
    final secondary = Color(config['secondary']);
    Widget line(String key, [bool primary = false]) => Text(row[key],
      maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: primary ? text : secondary, fontSize: 14, height: 1.35));
    Widget rate(int value, String label, String light, String active) => Expanded(child: Semantics(
      button: true, selected: score == value, label: config['labels'][label],
      child: InkWell(onTap: () => _vote(row, value),
        child: Center(child: Transform.flip(flipY: value < 0, child: Image.memory(config['praise'],
          color: Color(config[score == 0 ? light : active]), width: 20, height: 20)))),
    ));
    return InkWell(
      onTap: current && !config['chapter'] ? null : () => _act(row, 'select'),
      onLongPress: () => _menu(context, row),
      child: Column(children: [
        Expanded(child: Row(children: [
          SizedBox(width: 30, child: Padding(padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(children: [
              if (score >= 0) rate(1, 'like', 'lightRed', 'red'),
              if (score <= 0) rate(-1, 'dislike', 'lightBlue', 'blue'),
            ]))),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(children: [
                Expanded(child: line('name', true)),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: line('author')),
              ]),
              line('last'),
              if (row['words'] != '') line('words'),
              if (row['time'] != '') line('time'),
            ])),
          SizedBox(width: 40, child: current ? Center(child: Image.memory(config['check'],
            width: 24, height: 24, color: text)) : null),
        ])),
        const ReaderDivider(),
      ]),
    );
  }
}
