import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key});

  @override
  State<SettingsPanel> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsPanel> {
  static const _channel = MethodChannel('funread/settings');
  final _config = _channel.invokeMapMethod('config');
  List? _rows;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'dismissPicker' && mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (call.method == 'rows') setState(() => _rows = call.arguments);
      if (call.method == 'themeOption' || call.method == 'edit') {
        final config = await _config;
        if (mounted && config != null) _option(call.arguments, config, call.method == 'edit');
      }
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _option(Map option, Map config, bool edit) async {
    final labels = config['labels'] as Map;
    final key = option['key'];
    if (option.containsKey('blur')) {
      await _image(option, labels);
      return;
    }
    final secret = option['secret'] == true;
    String value = option['initial'] ?? '';
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(edit ? option['title'] : labels['name']),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (option['message'] != null) Text(option['message']),
        TextFormField(initialValue: value, obscureText: secret, autocorrect: !secret, enableSuggestions: !secret,
          autofocus: edit && (key as String).startsWith('web'),
          decoration: InputDecoration(hintText: edit ? option['hint'] : 'name'),
          onChanged: (text) => value = text),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(labels['cancel'])),
        TextButton(onPressed: () => Navigator.pop(context, value), child: Text(labels['ok'])),
      ],
    ));
    if (!mounted || result == null) return;
    if (edit) {
      await _channel.invokeMethod('edit', {'key': key, 'value': result});
    } else {
      await _channel.invokeMethod('saveTheme', {'key': key, 'name': result});
    }
  }

  Future<void> _tap(String key, Map config) async {
    final picker = await _channel.invokeMapMethod('tap', {'key': key});
    if (!mounted || picker == null) return;
    final icons = picker['icons'] as List?;
    final values = picker['values'] as List;
    if (icons == null) {
      final selected = await _channel.invokeMethod<int>('pickOption', {
        'title': picker['title'], 'items': picker['entries'], 'selected': values.indexOf(picker['value']),
      }).whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
      if (mounted && selected != null) {
        await _channel.invokeMethod('choose', {'key': key, 'value': values[selected]});
      }
      return;
    }
    final accent = Color(config['accent']);
    final choice = await showDialog<String>(context: context, builder: (context) {
      Widget item(int index) {
        final selected = picker['value'] == values[index];
        final icon = icons[index];
        return Semantics(checked: selected, inMutuallyExclusiveGroup: true, child: ListTile(
          onTap: () => Navigator.pop(context, values[index]),
          leading: icon == null ? null : Image.memory(icon, width: 40, height: 40),
          title: Text(picker['entries'][index]),
          trailing: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: selected ? accent : Color(config['secondary'])),
        ));
      }
      final choices = SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        children: List.generate(values.length, item)));
      final primary = Color(config['primary']);
      return Dialog(insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width * .1),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(color: primary, height: kToolbarHeight, padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: AlignmentDirectional.centerStart, child: Text(picker['title'], style: TextStyle(
              color: readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white,
              fontSize: 20, fontWeight: FontWeight.w500))),
          Flexible(child: choices),
        ]));
    }).whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
    if (choice != null && mounted) await _channel.invokeMethod('choose', {'key': key, 'value': choice});
  }

  Future<void> _image(Map row, Map labels) async {
    final theme = row.containsKey('blur');
    final actions = theme
        ? ['blur', 'select', if (row['selected'] == true) 'delete']
        : ['delete', 'select'];
    final action = theme || row['selected'] == true
        ? await showDialog<String>(context: context, builder: (context) => SimpleDialog(
            children: [
              for (final key in actions) SimpleDialogOption(
                onPressed: () => Navigator.pop(context, key), child: Text(labels[key])),
            ]))
        : 'select';
    if (action == null || !mounted) return;
    if (action != 'blur') {
      await _channel.invokeMethod(action, {'key': row['key']});
      return;
    }
    int blur = row['blur'];
    final value = await showDialog<int>(context: context, builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(labels['blur']),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$blur', style: const TextStyle(fontSize: 17)),
          Slider(value: blur.toDouble(), max: 25, divisions: 25,
            onChanged: (v) => update(() => blur = v.round())),
          Text(labels['hint']),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(labels['cancel'])),
          TextButton(onPressed: () => Navigator.pop(context, blur), child: Text(labels['ok'])),
        ],
      ),
    ));
    if (mounted && value != null) await _channel.invokeMethod('blur', {'key': row['key'], 'value': value});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final accent = Color(config['accent']);
      final List rows = _rows ?? config['rows'];
      Widget entry(Map row) {
        final key = row['key'];
        if (key == null) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 6),
            ReaderDivider(color: Color(config['divider'])),
            if ((row['title'] as String).isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: Text(row['title'],
                style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13))),
          ]);
        }
        final bool? checked = row['checked'];
        final enabled = row['enabled'] != false;
        void toggle(bool value) => _channel.invokeMethod('toggle', {'key': key, 'value': value});
        return MergeSemantics(child: InkWell(
          onLongPress: enabled && row['hold'] == true
              ? () => _channel.invokeMethod('hold', {'key': key}) : null,
          onTap: !enabled ? null : () {
            if (key == 'coverRule') {
              _channel.invokeMethod('coverRule', {'key': key});
            } else if (row.containsKey('selected')) {
              _image(row, config['labels']);
            } else if (checked == null) {
              _tap(key, config);
            } else {
              toggle(!checked);
            }
          },
          child: Container(constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(child: Opacity(opacity: enabled ? 1 : .5, child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row['title'], style: TextStyle(color: Color(config['text']), fontSize: 16)),
                  if ((row['description'] as String?)?.isNotEmpty == true) ...[
                    const SizedBox(height: 3),
                    Text(row['description'], style: TextStyle(color: Color(config['secondary']), fontSize: 13)),
                  ],
                ]))),
              if (row['color'] != null) Container(width: 30, height: 30,
                margin: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                decoration: BoxDecoration(shape: BoxShape.circle, color: Color(row['color']),
                  border: Border.all(color: Color(config['divider'])))),
              if (row['icon'] != null) Padding(padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                child: Image.memory(row['icon'], width: 50, height: 50)),
              if (row['entry'] != null) Flexible(child: Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Color(config['divider']), borderRadius: BorderRadius.circular(4)),
                child: Text(row['entry'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: Color(config['text']))))),
              if (checked != null) Switch(value: checked, activeThumbColor: accent,
                onChanged: enabled ? toggle : null),
            ])),
        ));
      }
      final list = ListView(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        children: [for (final row in rows) entry(row)]);
      final title = config['title'];
      if (title == null) {
        return ReaderTheme(config: config, child: Material(color: Color(config['background']), child: list));
      }
      void menu(String action) => _channel.invokeMethod<void>('menu', action);
      return ReaderTheme(config: config, child: Scaffold(
        backgroundColor: Color(config['background']),
        appBar: AppBar(
          leading: BackButton(onPressed: () => _channel.invokeMethod<void>('back')),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (config['mode'] != null)
              TextButton(onPressed: () => menu('mode'),
                style: TextButton.styleFrom(foregroundColor:
                  readerBrightness(Color(config['primary'])) == Brightness.dark ? Colors.white : Colors.black87),
                child: Text((config['mode'] as String).toUpperCase())),
            if (config['help'] != null)
              IconButton(onPressed: () => menu('help'), tooltip: config['help'],
                icon: ImageIcon(MemoryImage(config['helpIcon']))),
            if (config['log'] != null)
              PopupMenuButton<String>(onSelected: menu, itemBuilder: (_) => [
                PopupMenuItem(value: 'log', child: Text(config['log'])),
              ]),
          ],
        ),
        body: list,
      ));
    },
  );
}
