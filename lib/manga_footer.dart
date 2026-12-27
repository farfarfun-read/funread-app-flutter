import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'manga_settings.dart';

const _channel = MethodChannel('funread/mangaFooter');

class MangaFooterPanel extends StatefulWidget {
  const MangaFooterPanel({super.key});

  @override
  State<MangaFooterPanel> createState() => _MangaFooterState();
}

class _MangaFooterState extends State<MangaFooterPanel> {
  final _content = GlobalKey();
  Map? _config;
  String? _error;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      final flags = mangaFlags(config['saved']);
      config['flags'] = flags;
      await _channel.invokeMethod('draft', mangaFooterJson(flags));
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _set(String key, bool? value) async {
    if (value == null || _config!['flags'][key] == value) return;
    setState(() => _config!['flags'][key] = value);
    try {
      await _channel.invokeMethod('preview', mangaFooterJson(_config!['flags']));
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final labels = config['labels'];
    final flags = config['flags'];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });

    Widget option(String key, String label, [bool? radio]) {
      void tap() => _set(key, radio ?? !flags[key]);
      return MergeSemantics(child: InkWell(onTap: tap, child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(dimension: 32, child: radio == null
            ? Checkbox(value: flags[key], activeColor: accent, onChanged: (v) => _set(key, v))
            : Radio<bool>(value: radio, activeColor: accent)),
        Flexible(child: Text(labels[label])),
      ])));
    }

    Widget heading(String key) => Padding(
      padding: const EdgeInsets.only(top: 16), child: Text(labels[key]));
    Widget row(List<Widget> children) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, top: 8),
      child: Wrap(spacing: 10, children: children));
    Widget pair(String key, String first, String second) => RadioGroup<bool>(
      groupValue: flags[key], onChanged: (v) => _set(key, v),
      child: row([option(key, first, false), option(key, second, true)]),
    );

    return Material(
      color: Color(config['background']),
      textStyle: TextStyle(fontSize: 14, height: 1.4, color: Color(config['text'])),
      child: SingleChildScrollView(child: Padding(
        key: _content, padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(labels['title'], style: TextStyle(color: accent, fontSize: 18)),
          for (final section in const {
            'chapters': ['chapterLabel', 'chapter', 'name'],
            'pages': ['pageLabel', 'page'],
            'progress': ['ratioLabel', 'ratio'],
          }.entries) ...[
            heading(section.key),
            row([for (final key in section.value) option(key, key)]),
          ],
          heading('footer'),
          pair('hidden', 'show', 'hide'),
          pair('center', 'left', 'center'),
        ]),
      )),
    );
  }
}
