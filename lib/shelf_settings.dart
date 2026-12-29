import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ShelfSettingsPanel extends StatefulWidget {
  const ShelfSettingsPanel({super.key, this.config});
  final Map? config;

  @override
  State<ShelfSettingsPanel> createState() => _ShelfSettingsState();
}

class _ShelfSettingsState extends State<ShelfSettingsPanel> {
  static const _channel = MethodChannel('funread/shelfSettings');
  Map? _config;
  late Int32List _values;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _act('config');
  }

  Future<void> _act(String action) async {
    if (_busy) return;
    _busy = true;
    try {
      if (action == 'config') {
        final c = widget.config ?? (await _channel.invokeMapMethod(action))!;
        if (mounted) {
          setState(() {
            _config = c;
            _values = Int32List.fromList(c['values'] as Int32List);
            _busy = false;
            _error = null;
          });
        }
      } else if (widget.config != null) {
        Navigator.pop(context, action == 'save' ? _values : null);
      } else {
        await _channel.invokeMethod<void>(action, action == 'save' ? _values : null);
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message ?? e.code;
        });
      }
    }
  }

  void _set(int index, int? value) {
    if (!_busy && value != null) setState(() => _values[index] = value);
  }

  @override
  Widget build(BuildContext context) {
    final c = _config;
    if (c == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: () => _act('config'), child: Text(_error!))));
    }
    final labels = c['labels'];
    final accent = Color(c['accent']);
    final text = TextStyle(color: Color(c['text']), fontSize: 14, letterSpacing: 0);
    final compact = MediaQuery.textScalerOf(context).scale(14) <= 18;
    Widget choices(int index, String title, List names) => Expanded(
      child: RadioGroup<int>(
        groupValue: _values[index], onChanged: (v) => _set(index, v),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.all(6),
              child: Text(labels[title], style: text.copyWith(color: accent, fontSize: 16))),
          for (var i = 0; i < names.length; i++)
            MergeSemantics(child: InkWell(onTap: () => _set(index, i), child: Row(children: [
              SizedBox(width: 32, height: compact ? 32 : 48, child: Radio<int>(
                value: i, activeColor: accent, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)),
              Expanded(child: Text(names[i], style: text)),
            ]))),
        ]),
      ),
    );
    return ReaderTheme(config: c, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _act('cancel'))),
      Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Material(
        color: Color(c['card']), borderRadius: BorderRadius.circular(12), elevation: 24,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 19, 16, 21),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(left: 8),
                  child: Text(labels['title'], style: text.copyWith(fontSize: 20, fontWeight: FontWeight.w500))),
              Padding(padding: const EdgeInsets.fromLTRB(6, 12, 12, 0), child: Row(children: [
                Expanded(child: Text(labels['group'], style: text)),
                SizedBox(width: 92, height: compact ? 38 : 56, child: DropdownButton<int>(
                  underline: const SizedBox.shrink(), isExpanded: true,
                  value: _values[0], onChanged: (v) => _set(0, v),
                  items: [for (var i = 0; i < c['groups'].length; i++)
                    DropdownMenuItem(value: i, child: Text(c['groups'][i], style: text.copyWith(fontSize: 16)))])),
              ])),
              for (var i = 0; i < 4; i++)
                SwitchListTile(minTileHeight: compact ? 34 : null,
                  contentPadding: const EdgeInsets.only(left: 6), activeThumbColor: accent,
                  visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, dense: compact,
                  title: Text(c['switches'][i], style: text), value: _values[i + 3] == 1,
                  onChanged: (v) => _set(i + 3, v ? 1 : 0)),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                choices(1, 'view', c['layouts']), choices(2, 'sort', c['sorts']),
              ]),
              if (_error != null) Text(_error!),
            ]),
          )),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => _act('cancel'), child: Text(labels['cancel'], style: TextStyle(color: accent))),
            TextButton(onPressed: () => _act('save'), child: Text(labels['ok'], style: TextStyle(color: accent))),
            const SizedBox(width: 12),
          ]),
          const SizedBox(height: 4),
        ]),
      ))),
    ]));
  }
}
