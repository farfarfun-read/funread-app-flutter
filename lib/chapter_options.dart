import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ChapterOptionsPanel extends StatefulWidget {
  const ChapterOptionsPanel({super.key});

  @override
  State<ChapterOptionsPanel> createState() => _ChapterOptionsState();
}

class _ChapterOptionsState extends State<ChapterOptionsPanel> {
  static const _channel = MethodChannel('funread/chapterOptions');
  final _fields = <String, String>{};
  Map? _config;
  late bool _enabled;
  late String _date;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'dismissPicker') {
        await Navigator.of(context).maybePop();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = c;
        _enabled = c['enabled'];
        _date = c['date'];
        for (final key in ['start', 'value']) {
          _fields[key] = c[key].toString().characters.take(5).toString();
        }
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _act(String action) async {
    if (_busy) return;
    _busy = true;
    try {
      if (action == 'date') {
        await _channel.invokeMethod<void>('openDate');
        if (!mounted) return;
        try {
          final initial = DateTime.parse(_date);
          final date = await showDatePicker(
            context: context, initialDate: initial,
            firstDate: initial.year < 1900 ? initial : DateTime(1900),
            lastDate: initial.year > 2100 ? initial : DateTime(2100, 12, 31),
          );
          if (mounted && date != null) {
            setState(() => _date = date.toIso8601String().split('T').first);
          }
        } finally {
          if (mounted) await _channel.invokeMethod<void>('closeDate');
          _busy = false;
        }
      } else {
        await _channel.invokeMethod<void>(action, action == 'save'
          ? {..._fields, 'enabled': _enabled, 'date': _date} : null);
      }
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _config;
    if (c == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    }
    final labels = c['labels'];
    final bool simulation = c['simulation'];
    final accent = Color(c['accent']);
    final text = TextStyle(color: Color(c['text']), fontSize: 16, letterSpacing: 0);
    Widget number(String key, String hint) => SizedBox(width: simulation ? 52 : 60,
      child: TextFormField(
        initialValue: _fields[key], keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
        decoration: InputDecoration(hintText: hint, isDense: true, border: const OutlineInputBorder(),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: Color(c['border'] ?? 0x63acacac))),
          contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4)),
        style: text.copyWith(fontSize: 14), cursorColor: accent,
        onChanged: (s) => _fields[key] = s,
      ));
    Widget row(String key, Widget child, {double height = 63}) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Row(children: [
        Flexible(child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: key == 'enabled' ? 90 : 100),
          child: Text(labels[key], style: text))),
        if (key == 'date') Flexible(flex: 2, child: child) else child,
      ]),
    );
    Widget fields() {
      final first = row('first', number('start', labels['start']));
      final daily = row('daily', number('value', '3'));
      return LayoutBuilder(builder: (_, bounds) {
        if (bounds.maxWidth < 240 || MediaQuery.textScalerOf(context).scale(16) > 18) {
          return Column(children: [first, daily]);
        }
        return Row(children: [Expanded(child: first), const SizedBox(width: 8), Expanded(child: daily)]);
      });
    }
    return ReaderTheme(config: c, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _act('cancel'))),
      Padding(padding: MediaQuery.viewInsetsOf(context), child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Material(color: Color(c['background']), borderRadius: BorderRadius.circular(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
                child: Text(labels['title'], style: text.copyWith(fontSize: 20, fontWeight: FontWeight.w500))),
              if (simulation) Padding(padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 36),
                child: Column(children: [
                  row('enabled', Switch(value: _enabled, activeThumbColor: accent,
                    onChanged: (value) => setState(() => _enabled = value)), height: 60),
                  row('date', TextButton(onPressed: () => _act('date'),
                    child: Text(_date, style: text.copyWith(fontWeight: FontWeight.normal))), height: 65),
                  fields(),
                ]),
              ) else Padding(padding: const EdgeInsets.all(16), child: Wrap(
                alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 5, runSpacing: 8, children: [
                  Text(labels['chapter'], style: text), number('start', labels['start']),
                  Text(labels['to'], style: text), number('value', labels['end']),
                ],
              )),
              if (_error != null) Text(_error!),
            ]))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Wrap(alignment: WrapAlignment.end, children: [
                for (final key in ['cancel', 'ok']) TextButton(
                  onPressed: () => _act(key == 'ok' ? 'save' : key),
                  child: Text(labels[key].toString().toUpperCase(), style: TextStyle(color: accent))),
              ])),
          ]),
        ),
      ))),
    ]));
  }
}
