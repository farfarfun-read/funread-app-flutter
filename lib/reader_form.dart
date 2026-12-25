import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ReaderForm extends StatefulWidget {
  const ReaderForm.favorite({super.key}) : variable = false;
  const ReaderForm.variable({super.key}) : variable = true;

  final bool variable;

  @override
  State<ReaderForm> createState() => _ReaderFormState();
}

class _ReaderFormState extends State<ReaderForm> {
  late final _editor = MethodChannel(widget.variable ? 'funread/variableEditor' : 'funread/favoriteEditor');
  final _fields = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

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
        if (widget.variable) {
          await precacheImage(MemoryImage(config['save']), context);
          if (!mounted) return;
        }
        setState(() {
          _config = config;
          final keys = widget.variable ? ['variable'] : ['title', 'group'];
          for (final key in keys) {
            _fields[key] = TextEditingController(text: config[key]);
          }
          _busy = false;
          _error = null;
        });
      } else {
        final data = method != 'save' ? null
          : widget.variable ? _fields['variable']!.text
          : _fields.map((key, field) => MapEntry(key, field.text));
        await _editor.invokeMethod<void>(method, data);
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
        style: TextStyle(color: accent, fontSize: 14, height: 19 / 14, letterSpacing: 0))),
    ));
    Widget caption(String value) => Padding(padding: const EdgeInsets.all(3), child: Text(value,
      style: TextStyle(color: accent, fontSize: 14, letterSpacing: 0)));
    return ReaderTheme(config: config, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _action('cancel'))),
      // Android centers odd-height dialogs by rounding the top edge down.
      Padding(padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16) +
          EdgeInsets.only(bottom: widget.variable ? 0 : 1 / MediaQuery.devicePixelRatioOf(context)), child: Center(
        child: Material(color: Color(config['card']), borderRadius: BorderRadius.circular(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: kToolbarHeight, child: AppBar(primary: false, elevation: widget.variable ? 5 : 0,
              automaticallyImplyLeading: false, title: widget.variable
                  ? Text(config['title'])
                  : Text(labels['favorite'], style: const TextStyle(letterSpacing: 0)),
              actions: [
                if (widget.variable) IconButton(tooltip: labels['save'],
                  icon: ImageIcon(MemoryImage(config['save'])), onPressed: () => _action('save')),
              ])),
            Flexible(child: SingleChildScrollView(
              padding: widget.variable ? EdgeInsets.zero : const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.variable) ...[
                caption('variable'),
                Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: TextFormField(
                  controller: _fields['variable'], maxLines: null, cursorColor: accent,
                  style: TextStyle(fontSize: 18, color: Color(config['text'])),
                  decoration: const InputDecoration(isDense: true,
                    contentPadding: EdgeInsets.only(top: 12, bottom: 4)),
                )),
                caption(labels['comment']),
                Padding(padding: const EdgeInsets.all(3), child: SelectableText(config['comment'],
                  style: TextStyle(fontSize: 14, color: Color(config['secondary']), letterSpacing: 0))),
              ] else for (final key in ['title', 'group'])
                Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 0), child: TextFormField(
                  controller: _fields[key], maxLines: null,
                  cursorColor: accent, style: TextStyle(fontSize: 18, color: Color(config['text'])),
                  decoration: ruleInput(labels[key == 'group' ? 'groupName' : key], accent)
                      .copyWith(
                        constraints: const BoxConstraints(minHeight: 56),
                        contentPadding: const EdgeInsets.only(top: 2, bottom: 1),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Color(config['text']).withValues(alpha: .47))),
                      ),
                )),
              if (_error != null) Text(_error!),
            ]))),
            if (!widget.variable) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: SizedBox(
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
