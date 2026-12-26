import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/groupEdit');

class GroupEditPanel extends StatefulWidget {
  const GroupEditPanel({super.key});

  @override
  State<GroupEditPanel> createState() => _GroupEditState();
}

class _GroupEditState extends State<GroupEditPanel> {
  final _name = TextEditingController();
  Map? _config;
  String? _error;
  Uint8List? _cover;
  int _revision = 0;
  int _sort = -1;
  bool _refresh = true;
  bool _saving = false;
  bool _importingCover = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'coverLoading') setState(() => _importingCover = call.arguments);
      if (call.method == 'cover') await _action('preview');
    });
    _action('config');
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _name.dispose();
    super.dispose();
  }

  Future<void> _action(String key) async {
    if (_saving) return;
    try {
      if (key == 'config') {
        final config = await _channel.invokeMapMethod('config');
        if (!mounted) return;
        setState(() {
          _config = config;
          _name.text = config!['name'];
          _sort = config['sort'];
          _refresh = config['refresh'];
          _importingCover = config['importingCover'] == true;
          _error = null;
        });
        await _action('preview');
      } else if (key == 'preview') {
        final revision = ++_revision;
        final bytes = await _channel.invokeMethod<Uint8List>('preview');
        if (mounted && revision == _revision) setState(() => _cover = bytes);
      } else if (key == 'save') {
        setState(() {
          _saving = true;
          _error = null;
        });
        final accepted = await _channel.invokeMethod<bool>(key, {
          'name': _name.text, 'sort': _sort, 'refresh': _refresh,
        });
        if (mounted && accepted != true) setState(() => _saving = false);
      } else {
        await _channel.invokeMethod<void>(key);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message ?? error.code;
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
    final labels = config['labels'] as Map;
    final sorts = config['sorts'] as List;
    final accent = Color(config['accent']);
    final text = Color(config['text']);
    Widget button(String key) => Padding(padding: const EdgeInsets.all(6), child: InkWell(
      onTap: _saving || (_importingCover && key != 'cancel') ? null : () => _action(key == 'ok' ? 'save' : key),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(labels[key], style: TextStyle(color: accent))),
    ));
    void toggle() => setState(() => _refresh = !_refresh);
    return ReaderTheme(config: config, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _action('cancel'))),
      Padding(padding: MediaQuery.viewInsetsOf(context), child: Center(child: FractionallySizedBox(
        widthFactor: .9, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(color: Color(config['background']), child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: kToolbarHeight, child: AppBar(primary: false, elevation: 5,
              automaticallyImplyLeading: false, title: Text(labels['title']))),
            ColoredBox(color: Color(config['card']), child: Padding(
              padding: const EdgeInsets.all(6), child: Row(children: [
                InkWell(onTap: _saving || _importingCover ? null : () => _action('cover'), child: SizedBox(width: 90, height: 126,
                  child: Semantics(image: true, label: labels['cover'], child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _importingCover ? const Center(child: CircularProgressIndicator())
                        : _cover == null ? null : Image.memory(_cover!, fit: BoxFit.cover),
                  )),
                )),
                const SizedBox(width: 6),
                Expanded(child: Column(children: [
                  TextField(controller: _name, readOnly: _saving, maxLines: 2, minLines: 1,
                    style: TextStyle(fontSize: 18, color: text), cursorColor: accent,
                    decoration: ruleInput(labels['name'], accent)),
                  Row(children: [
                    Padding(padding: const EdgeInsets.fromLTRB(3, 3, 9, 3), child: Text(labels['sort'],
                      style: TextStyle(color: text))),
                    Expanded(child: DropdownButtonHideUnderline(child: DropdownButton<int>(
                      value: _sort, isDense: true, isExpanded: true,
                      onChanged: _saving ? null : (value) { if (value != null) setState(() => _sort = value); },
                      items: [
                        for (var i = 0; i < sorts.length; i++) DropdownMenuItem(value: i - 1,
                          child: Text(sorts[i], maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ))),
                  ]),
                  MergeSemantics(child: InkWell(onTap: _saving ? null : toggle, child: Row(children: [
                    SizedBox(width: 32, height: 36, child: Checkbox(
                      activeColor: accent, value: _refresh, onChanged: _saving ? null : (_) => toggle())),
                    Expanded(child: Text(labels['refresh'], style: TextStyle(color: text))),
                  ]))),
                ])),
              ]),
            )),
            if (_error != null) Text(_error!),
            OverflowBar(alignment: config['canDelete'] ? MainAxisAlignment.spaceBetween : MainAxisAlignment.end, children: [
              if (config['canDelete']) button('delete'),
              Wrap(alignment: WrapAlignment.end, children: [button('cancel'), button('ok')]),
            ]),
          ]),
        ))),
      ))),
    ]));
  }
}
