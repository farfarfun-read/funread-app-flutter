import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

String urlOptionText(Map<String, Object> values) {
  final options = <String, Object>{};
  for (final key in ['body', 'charset', 'headers', 'js', 'method', 'retry', 'type', 'webJs', 'webView']) {
    final value = values[key];
    if (value == true) {
      options[key] = true;
    } else if (value is String && value.trim().isNotEmpty) {
      final text = value.trim();
      if (key == 'retry') {
        final count = int.tryParse(text);
        if (count != null && count >= 0 && count <= 0x7fffffff) options[key] = count;
      } else if (key == 'headers' || key == 'body' &&
          (text.startsWith('{') && text.endsWith('}') || text.startsWith('[') && text.endsWith(']'))) {
        final parsed = ruleData(value);
        if (parsed is Map) options[key] = parsed;
        if (key == 'body' && parsed is List) options[key] = parsed;
      } else {
        options[key] = value;
      }
    }
  }
  void omitNulls(Object? item) {
    if (item is Map) {
      item.removeWhere((_, value) => value == null);
      item.values.forEach(omitNulls);
    } else if (item is List) {
      item.forEach(omitNulls);
    }
  }
  omitNulls(options);
  return const JsonEncoder.withIndent('  ').convert(options)
      .replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');
}

class UrlOptionPanel extends StatefulWidget {
  const UrlOptionPanel({super.key, this.config, this.submit}) : assert((config == null) == (submit == null));
  final Map? config;
  final ValueChanged<String?>? submit;

  @override
  State<UrlOptionPanel> createState() => _UrlOptionState();
}

class _UrlOptionState extends State<UrlOptionPanel> {
  static const _channel = MethodChannel('funread/urlOption');
  late Future<Map?> _config = widget.config == null ? _channel.invokeMapMethod('config') : Future.value(widget.config);
  final _values = <String, Object>{'webView': false};
  bool _busy = false;
  String? _error;

  Future<void> _finish(bool save) async {
    if (_busy) return;
    _busy = true;
    try {
      final text = save ? urlOptionText(_values) : null;
      if (widget.submit case final submit?) {
        submit(text);
      } else {
        await _channel.invokeMethod<void>(save ? 'save' : 'cancel', text);
      }
    } on FormatException catch (e) {
      if (mounted) setState(() { _busy = false; _error = e.message; });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message ?? e.code;
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    if (snapshot.hasError) {
      return Material(child: Center(child: TextButton(
        onPressed: () => setState(() => _config = _channel.invokeMapMethod('config')),
        child: Text(snapshot.error.toString()),
      )));
    }
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final text = Color(config['text']);
    final secondary = Color(config['secondary']);
    final labels = config['labels'];
    final useWebView = _values['webView'] as bool;
    void toggle() => setState(() => _values['webView'] = !useWebView);
    Widget field(String key, [List<String>? suggestions]) {
      void change(String value) => _values[key] = value;
      Widget input([TextEditingController? controller, FocusNode? focus]) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 1, 4, 7),
        child: TextField(
          controller: controller, focusNode: focus, onChanged: change, autocorrect: false,
          style: TextStyle(fontSize: 18, color: text), cursorColor: accent,
          decoration: ruleInput(key, accent).copyWith(
            alignLabelWithHint: true,
            constraints: const BoxConstraints(minHeight: 49),
            contentPadding: const EdgeInsets.only(top: 3, bottom: 2),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
          ),
          maxLines: suggestions != null || key == 'retry' ? 1 : null,
          keyboardType: key == 'retry' ? TextInputType.number : null,
          inputFormatters: key == 'retry' ? [FilteringTextInputFormatter.digitsOnly] : null,
        ),
      );
      if (suggestions == null) return input();
      return Autocomplete<String>(
        optionsBuilder: (value) => suggestions.where(
          (item) => item.toLowerCase().startsWith(value.text.toLowerCase())),
        onSelected: change,
        fieldViewBuilder: (context, controller, focus, submit) => input(controller, focus),
      );
    }

    return ReaderTheme(config: config, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _finish(false))),
      Padding(padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16), child: Center(
        child: Material(color: Color(config['card']), borderRadius: BorderRadius.circular(14),
          child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text(labels['title'], style: TextStyle(color: secondary,
                fontSize: 18, fontWeight: FontWeight.bold))),
              Semantics(button: true, child: InkWell(onTap: () => _finish(true), child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 43),
                child: Padding(padding: const EdgeInsets.all(12), child: Text(labels['ok'],
                  style: TextStyle(color: secondary))),
              ))),
            ]),
            const SizedBox(height: 10),
            Flexible(child: SingleChildScrollView(child: Column(children: [
              Align(alignment: AlignmentDirectional.centerStart, child: MergeSemantics(
                child: InkWell(onTap: toggle, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox.square(dimension: 32, child: Checkbox(
                    value: useWebView, activeColor: accent, onChanged: (_) => toggle(),
                  )),
                  Text('useWebView', style: TextStyle(color: text)),
                ])),
              )),
              field('method', const ['POST', 'GET']),
              field('charset', List<String>.from(config['charsets'])),
              for (final key in ['headers', 'body', 'type', 'retry', 'webJs', 'js']) field(key),
            ]))),
            if (_error != null) Text(_error!),
          ])),
        ),
      )),
    ]));
  });
}
