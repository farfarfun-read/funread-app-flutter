import 'package:flutter/material.dart';

import 'reader_theme.dart';

class ReaderForm extends StatefulWidget {
  const ReaderForm.favorite({super.key, required this.config, required this.submit}) : variable = false;
  const ReaderForm.variable({super.key, required this.config, required this.submit}) : variable = true;

  final Map config;
  final Future<void> Function(String, dynamic) submit;
  final bool variable;

  @override
  State<ReaderForm> createState() => _ReaderFormState();
}

class _ReaderFormState extends State<ReaderForm> {
  final _fields = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  bool _busy = false;
  bool _editing = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    for (final key in widget.variable ? ['variable'] : ['title', 'group']) {
      _fields[key] = TextEditingController(text: widget.config[key]);
    }
  }

  Future<void> _action(String method) async {
    if (_busy) return;
    _busy = true;
    try {
      final data = method != 'save'
          ? null
          : widget.variable
          ? _fields['variable']!.text
          : _fields.map((key, field) => MapEntry(key, field.text));
      await widget.submit(method, data);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final labels = config['labels'];
    final accent = Color(config['accent']);
    Widget button(String key) => Semantics(
      button: true,
      child: InkWell(
        onTap: () => _action(key == 'ok' ? 'save' : key),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            labels[key],
            style: TextStyle(color: accent, fontSize: 14, height: 19 / 14, letterSpacing: 0),
          ),
        ),
      ),
    );
    Widget caption(String value) => Padding(
      padding: const EdgeInsets.all(3),
      child: Text(value, style: TextStyle(color: accent, fontSize: 14, letterSpacing: 0)),
    );
    return ReaderTheme(
      config: config,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _action('cancel')),
          ),
          // Android centers odd-height dialogs by rounding the top edge down.
          Padding(
            padding:
                MediaQuery.viewInsetsOf(context) +
                const EdgeInsets.all(16) +
                EdgeInsets.only(bottom: widget.variable ? 0 : 1 / MediaQuery.devicePixelRatioOf(context)),
            child: Center(
              child: Material(
                color: Color(config['card']),
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: kToolbarHeight,
                      child: AppBar(
                        primary: false,
                        elevation: widget.variable ? 5 : 0,
                        automaticallyImplyLeading: false,
                        title: widget.variable
                            ? Text(config['title'])
                            : Text(labels['favorite'], style: const TextStyle(letterSpacing: 0)),
                        actions: [
                          if (widget.variable)
                            IconButton(
                              tooltip: labels['save'],
                              icon: const ImageIcon(AssetImage('assets/navigation/save.png')),
                              onPressed: () => _action('save'),
                            ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: widget.variable ? EdgeInsets.zero : const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.variable) ...[
                              caption('variable'),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                                child: Focus(
                                  onFocusChange: (focused) => setState(() => _editing = focused),
                                  child: TextFormField(
                                    controller: _fields['variable'],
                                    maxLines: null,
                                    cursorColor: accent,
                                    style: TextStyle(fontSize: 18, color: Color(config['text'])),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      helperText: _editing ? '请勿填写密码或 Cookie。' : null,
                                      helperMaxLines: 2,
                                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                    ),
                                  ),
                                ),
                              ),
                              caption(labels['comment']),
                              Padding(
                                padding: const EdgeInsets.all(3),
                                child: SelectableText(
                                  config['comment'],
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Color(config['secondary']),
                                    letterSpacing: 0,
                                  ),
                                ),
                              ),
                            ] else
                              for (final key in ['title', 'group'])
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                                  child: TextFormField(
                                    controller: _fields[key],
                                    maxLines: null,
                                    cursorColor: accent,
                                    style: TextStyle(fontSize: 18, color: Color(config['text'])),
                                    decoration: ruleInput(labels[key == 'group' ? 'groupName' : key], accent)
                                        .copyWith(
                                          constraints: const BoxConstraints(minHeight: 56),
                                          contentPadding: const EdgeInsets.only(top: 2, bottom: 1),
                                          enabledBorder: UnderlineInputBorder(
                                            borderSide: BorderSide(
                                              color: Color(config['text']).withValues(alpha: .47),
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                            if (_error != null) Text(_error!),
                          ],
                        ),
                      ),
                    ),
                    if (!widget.variable)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              button('delete'),
                              Wrap(children: [button('cancel'), button('ok')]),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
