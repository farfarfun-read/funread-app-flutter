import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class MangaStatusPanel extends StatefulWidget {
  const MangaStatusPanel({super.key});

  @override
  State<MangaStatusPanel> createState() => _MangaStatusState();
}

class _MangaStatusState extends State<MangaStatusPanel> {
  static const _channel = MethodChannel('funread/mangaStatus');
  late final Future<Map?> _config;
  Map? _latest;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'state') return;
      final next = call.arguments as Map;
      if (_latest == null || next['revision'] > _latest!['revision']) {
        setState(() => _latest = next);
      }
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
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final initial = config['state'] as Map;
      final state = _latest != null && _latest!['revision'] > initial['revision'] ? _latest! : initial;
      if (!state['loading']) {
        if (state['hidden']) return const SizedBox.shrink();
        return _Footer(config, state);
      }
      final message = state['message'] as String?;
      return Material(
        color: Color(config['background']),
        textStyle: TextStyle(color: Color(config['text']), fontSize: 14),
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
  const _Footer(this.config, this.state);

  final Map config;
  final Map state;

  Widget _text(String value) {
    const style = TextStyle(inherit: false, fontSize: 10, height: 1);
    return Stack(children: [
      ExcludeSemantics(child: Text(value, maxLines: 1, style: style.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Color(config['outline']),
        shadows: const [Shadow(color: Color(0xff808080), blurRadius: 2, offset: Offset(1, 1))],
      ))),
      Text(value, maxLines: 1, style: style.copyWith(color: Color(config['foreground']))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    final center = state['center'] as bool;
    return IgnorePointer(child: Padding(
      padding: EdgeInsets.fromLTRB(20.0 + (insets.left >= 10 ? insets.left : 0.0), 10,
        20.0 + (insets.right >= 10 ? insets.right : 0.0), 10),
      child: Row(children: [
        if (center) ExcludeSemantics(child: Opacity(opacity: 0, child: _text(state['clock']))),
        Expanded(child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: center ? Alignment.center : Alignment.centerLeft,
          child: _text(state['label']),
        )),
        _text(state['clock']),
      ]),
    ));
  }
}
