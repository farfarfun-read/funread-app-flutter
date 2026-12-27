import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'number_picker.dart';
import 'manga_settings.dart';
import 'manga_pages.dart';
import 'reader_menu.dart';

Map _menuData(Map config, Map state) {
  final controls = state['controls'] as Map;
  final style = config['menuStyle'] as Map;
  final options = style['options'] as List;
  final flags = state['flags'] as int;
  final count = controls['count'] as int;
  return {
    ...config, ...style, ...controls,
    'max': count > 0 ? count - 1 : 0,
    'checks': {for (var i = 0; i < options.length; i++) options[i]: flags & (1 << i) != 0},
  };
}

class MangaStatusPanel extends StatefulWidget {
  const MangaStatusPanel({super.key});

  @override
  State<MangaStatusPanel> createState() => _MangaStatusState();
}

class _MangaStatusState extends State<MangaStatusPanel> {
  static const _channel = MethodChannel('funread/mangaStatus');
  late final Future<Map?> _config;
  Map? _latest;
  MangaRows? _rows;
  final _pages = GlobalKey<MangaPagesState>();

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'number') {
        final config = await _config;
        if (!mounted || config == null) return null;
        return showNumberPicker(context, config, call.arguments);
      }
      if (!mounted) return null;
      if (call.method == 'dismissPicker') {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
        return null;
      }
      if (call.method == 'chapters') {
        setState(() => _rows = MangaRows(call.arguments as List));
        return null;
      }
      if (call.method == 'progress') {
        final pair = call.arguments as List;
        _pages.currentState?.progress(pair[0], pair[1]);
        return null;
      }
      if (call.method == 'scroll') {
        _pages.currentState?.scroll(call.arguments as int);
        return null;
      }
      if (call.method != 'state') return null;
      final next = call.arguments as Map;
      if (_latest == null || next['revision'] > _latest!['revision']) {
        setState(() => _latest = next);
      }
      return null;
    });
    _config = _channel.invokeMapMethod('config');
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final initial = config['state'] as Map;
      final state = _latest != null && _latest!['revision'] > initial['revision'] ? _latest! : initial;
      if (!state['loading']) {
        final footer = state['footer'] as Map?;
        final flags = footer == null ? null : mangaFlags(footer['saved']);
        final rows = _rows ??= MangaRows(config['chapters'] as List? ?? const []);
        return Material(color: Color(config['paper'] ?? config['background']), child: Stack(
          fit: StackFit.expand, children: [
            if (rows.chapters.isNotEmpty) MangaPages(key: _pages, rows: rows,
              load: (id, token) => _channel.invokeMethod<Uint8List>('image', {'id': id, 'token': token}),
              cancel: (token) => _channel.invokeMethod<void>('cancel', token),
              onCenter: (id, jump) => _channel.invokeMethod<void>('center', {'id': id, 'jump': jump}),
              onMore: () => _channel.invokeMethod<void>('more'),
              onMenu: () => _channel.invokeMethod<void>('menu'),
              state: {...state, ...mangaPresentation(state)}),
            if (footer != null && flags != null && !flags['hidden']!) Positioned(left: 0, right: 0, bottom: 0, height: 30,
              child: _Footer(state['clock'], flags['center']!, mangaLabel(flags, config['labels'], footer))),
            if (state['menu'] == true)
              ReaderMenuView(data: _menuData(config, state), channel: _channel),
          ],
        ));
      }
      final message = state['message'] as String?;
      return Material(
        color: Color(config['background']),
        textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Color(config['text']), fontSize: 14),
        child: Center(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (message == null) ...[
            if (!config['ink']) const SizedBox.square(
              dimension: 36,
              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3, strokeCap: StrokeCap.round),
            ),
            const SizedBox(height: 10),
            Text(config['labels']['loading']),
          ] else ...[
            Text(message),
            if (state['retry']) TextButton(
              onPressed: () => _channel.invokeMethod('retry', state['revision']),
              style: TextButton.styleFrom(foregroundColor: Color(config['accent']),
                padding: const EdgeInsets.all(16), textStyle: const TextStyle(fontSize: 18)),
              child: const Text('重新加载'),
            ),
          ],
        ]))),
      );
    },
  );
}

class _Footer extends StatelessWidget {
  const _Footer(this.clock, this.center, this.label);

  final String clock, label;
  final bool center;

  Widget _text(String value) {
    const style = TextStyle(inherit: false, fontSize: 8, height: 10 / 8);
    return Stack(children: [
      ExcludeSemantics(child: Text(value, maxLines: 1, style: style.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xc8ffffff),
        shadows: const [Shadow(color: Color(0xff808080), blurRadius: 2, offset: Offset(1, 1))],
      ))),
      Text(value, maxLines: 1, style: style.copyWith(color: const Color(0xc8000000))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    return IgnorePointer(child: Padding(
      padding: EdgeInsets.fromLTRB(20.0 + (insets.left >= 10 ? insets.left : 0.0), 10,
        20.0 + (insets.right >= 10 ? insets.right : 0.0), 10),
      child: Row(children: [
        if (center) ExcludeSemantics(child: Opacity(opacity: 0, child: _text(clock))),
        Expanded(child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: center ? Alignment.center : Alignment.centerLeft,
          child: _text(label),
        )),
        _text(clock),
      ]),
    ));
  }
}
