import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'number_picker.dart';
import 'reader_choice.dart';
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
      if (call.method == 'number') {
        final config = await _config;
        if (!mounted || config == null) return null;
        return showNumberPicker(context, config, call.arguments);
      }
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

  Future<T?> _dialog<T>(Map config, WidgetBuilder builder, {double width = .95, double radius = 12}) =>
    showDialog<T>(context: context, barrierColor: const Color(0x99000000), builder: (context) {
      final size = MediaQuery.sizeOf(context).width * width;
      return ReaderTheme(config: config, child: Dialog(
        insetPadding: const EdgeInsets.symmetric(vertical: 12),
        constraints: BoxConstraints.tightFor(width: size),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        clipBehavior: Clip.antiAlias,
        backgroundColor: Color(config['background']),
        child: SingleChildScrollView(child: Builder(builder: builder)),
      ));
    });

  Widget _form<T>(BuildContext context, Map config, String title, Widget content, T Function() value) {
    final labels = config['labels'] as Map;
    final accent = Color(config['accent']);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        child: Text(title, style: TextStyle(color: Color(config['text'] ?? 0xff212121),
          fontSize: 20, height: 1.2, fontWeight: FontWeight.w500, letterSpacing: 0))),
      content,
      Padding(padding: const EdgeInsetsDirectional.only(end: 12, top: 14, bottom: 4),
        child: Wrap(alignment: WrapAlignment.end, children: [
          for (final key in ['cancel', 'ok'])
            TextButton(onPressed: () => Navigator.pop(context, key == 'ok' ? value() : null),
              child: Text((labels[key] as String).toUpperCase(), style: TextStyle(color: accent, letterSpacing: 0))),
        ])),
    ]);
  }

  Future<void> _option(Map option, Map config, bool edit) async {
    final labels = config['labels'] as Map;
    final key = option['key'];
    if (option.containsKey('blur')) {
      await _image(option, config);
      return;
    }
    final secret = key == 'localPassword' || key == 'web_dav_password';
    final accent = Color(config['accent']);
    final hint = !edit ? 'name' : switch (key) {
      'localPassword' => 'password',
      'userAgent' => option['title'],
      _ => null,
    };
    String value = option['initial'] ?? '';
    final result = await _dialog<String>(config, (context) => _form<String>(context, config,
      edit ? option['title'] : labels['name'],
      Padding(padding: EdgeInsets.symmetric(horizontal: edit ? 24 : 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (key == 'localPassword' && option['summary'] != null)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(option['summary'])),
          TextFormField(initialValue: value, obscureText: secret, autocorrect: !secret, enableSuggestions: !secret,
            enableIMEPersonalizedLearning: !secret, cursorColor: accent,
            style: const TextStyle(fontSize: 18, height: 1.3, letterSpacing: 0),
            autofocus: edit && (key as String).startsWith('web'),
            decoration: InputDecoration(hintText: hint, isDense: true,
              contentPadding: const EdgeInsets.only(top: 12, bottom: 4),
              enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2))),
            onChanged: (text) => value = text),
        ])), () => value));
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
      final options = {
        'title': picker['title'], 'items': picker['entries'], 'selected': values.indexOf(picker['value']),
      };
      // The reader panel occupies only the lower part of its window.
      final selection = config['title'] == null
          ? _channel.invokeMethod<int>('pickOption', options)
          : showDialog<int>(context: context, barrierColor: const Color(0x99000000), builder: (context) =>
            ReaderTheme(config: config, child: Dialog(
              insetPadding: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: SizedBox(width: double.infinity, height: 112 + 48.0 * values.length,
                child: ReaderChoiceList(config: {...config, ...options},
                  select: (index) => Navigator.pop(context, index))),
            )));
      final selected = await selection.whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
      if (mounted && selected != null) {
        await _channel.invokeMethod('choose', {'key': key, 'value': values[selected]});
      }
      return;
    }
    final accent = Color(config['accent']);
    final choice = await _dialog<String>(config, (context) {
      final primary = Color(config['primary']);
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(color: primary, height: kToolbarHeight, padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: AlignmentDirectional.centerStart, child: Text(picker['title'], style: TextStyle(
            color: readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white,
            fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: 0))),
        for (final (index, value) in values.indexed)
          Semantics(checked: value == picker['value'], inMutuallyExclusiveGroup: true, child: InkWell(
            onTap: () => Navigator.pop(context, value), child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(children: [
                if (icons[index] != null) ...[
                  Image.memory(icons[index], width: 24, height: 24), const SizedBox(width: 14),
                ],
                Expanded(child: Text(picker['entries'][index], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 18, letterSpacing: 0, color: Color(config['text'])))),
                Icon(value == picker['value'] ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: value == picker['value'] ? accent : Color(config['secondary'])),
              ])))),
      ]);
    }, width: .7, radius: 2).whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
    if (choice != null && mounted) await _channel.invokeMethod('choose', {'key': key, 'value': choice});
  }

  Future<void> _image(Map row, Map config) async {
    final labels = config['labels'] as Map;
    final theme = row.containsKey('blur');
    final actions = theme
        ? ['blur', 'select', if (row['selected'] == true) 'delete']
        : ['delete', 'select'];
    final action = theme || row['selected'] == true
        ? await _dialog<String>(config, (context) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8), child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final key in actions) InkWell(onTap: () => Navigator.pop(context, key),
                child: Container(alignment: AlignmentDirectional.centerStart,
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(labels[key], style: const TextStyle(fontSize: 16, letterSpacing: 0)))),
            ])), width: 1)
        : 'select';
    if (action == null || !mounted) return;
    if (action != 'blur') {
      await _channel.invokeMethod(action, {'key': row['key']});
      return;
    }
    int blur = row['blur'];
    final value = await _dialog<int>(config, (context) => StatefulBuilder(
      builder: (context, update) => _form<int>(context, config, labels['blur'], Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$blur', style: const TextStyle(fontSize: 17)),
          Slider(value: blur.toDouble(), max: 25, divisions: 25, activeColor: Color(config['accent']),
            onChanged: (v) => update(() => blur = v.round())),
          Text(labels['hint'], style: TextStyle(color: Color(config['secondary'] ?? 0xff757575),
            fontSize: 14, height: 1.15, letterSpacing: 0)),
        ])), () => blur),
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
              _image(row, config);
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
              if (row['entry'] != null) ConstrainedBox(constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .45), child: Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Color(config['divider']), borderRadius: BorderRadius.circular(16)),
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
