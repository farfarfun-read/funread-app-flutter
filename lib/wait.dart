import 'dart:math' show pi;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WaitPanel extends StatefulWidget {
  const WaitPanel({super.key, this.shelfLink = false});

  final bool shelfLink;

  @override
  State<WaitPanel> createState() => _WaitPanelState();
}

class _WaitPanelState extends State<WaitPanel> {
  late final _channel = MethodChannel(widget.shelfLink ? 'funread/shelfLink' : 'funread/wait');
  bool? _loading;
  bool _cancelled = false;
  late final _config = _channel.invokeMapMethod('config');
  final _content = GlobalKey();
  String? _message;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'loading') setState(() => _loading = call.arguments as bool);
      if (call.method == 'message') setState(() => _message = call.arguments as String);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      MediaQuery.sizeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _content.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod<void>('height', height);
        }
      });
      if (widget.shelfLink) {
        final scale = MediaQuery.textScalerOf(context);
        // The original keeps space for three invisible book metadata rows while loading.
        final rows = scale.scale(16) * (22 / 16) + scale.scale(14) * (38 / 14);
        return Material(color: Color(config['background']), child: SingleChildScrollView(
          child: Column(key: _content, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.all(18), child: Text(config['labels']['title'],
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(config['text']),
                height: 22 / 16, letterSpacing: 0))),
            SizedBox(height: rows, child: Center(
              child: (_loading ?? config['loading'] as bool) ? RotatingArcs(Color(config['accent'])) : null)),
            Align(alignment: Alignment.centerRight, child: Semantics(button: true, child: InkWell(
              onTap: () {
                if (_cancelled) return;
                _cancelled = true;
                _channel.invokeMethod<void>('cancel');
              },
              child: Padding(padding: const EdgeInsets.all(16), child: Text(config['labels']['cancel'],
                style: TextStyle(fontSize: 14, height: 19 / 14, letterSpacing: 0, color: Color(config['secondary'])))),
            ))),
          ]),
        ));
      }
      return Material(color: Color(config['background']), child: Center(
        child: SingleChildScrollView(child: waitMessage(context, _message ?? config['message'],
          Color(config['text']), Color(config['accent']), key: _content)),
      ));
    },
  );
}

Widget waitMessage(BuildContext context, String message, Color text, Color accent, {Key? key}) => Padding(
  key: key,
  padding: const EdgeInsets.all(20),
  child: Row(mainAxisSize: MainAxisSize.min, children: [
    if (MediaQuery.disableAnimationsOf(context))
      Icon(Icons.refresh, size: 30, color: accent)
    else
      Padding(padding: const EdgeInsets.all(5), child: SizedBox.square(
        dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: accent))),
    Flexible(child: Padding(padding: const EdgeInsets.all(6),
      child: Text(message, textAlign: TextAlign.center,
        style: TextStyle(color: text, fontSize: 14, height: 22 / 14, letterSpacing: 0)))),
  ]),
);

class FileLoading extends StatelessWidget {
  const FileLoading({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: const MethodChannel('funread/fileLoading').invokeMapMethod('config'),
    builder: (_, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      return Semantics(label: config['labels']['loading'],
        child: RotatingArcs(Color(config['accent']), compact: true));
    },
  );
}

class RotatingArcs extends StatefulWidget {
  const RotatingArcs(this.color, {super.key, this.compact = false});
  final bool compact;
  final Color color;

  @override
  State<RotatingArcs> createState() => _RotatingArcsState();
}

class _RotatingArcsState extends State<RotatingArcs> with SingleTickerProviderStateMixin {
  int angle = 10;
  int sweep = 10;
  bool growing = true;

  // RotateLoading advances ten degrees per frame and shrinks twice as fast as it grows.
  late final ticker = createTicker((_) => setState(() {
    angle = (angle + 10) % 360;
    if (growing) {
      sweep += 2;
    } else if (sweep > 10) {
      sweep -= 4;
    }
    if (sweep >= 160 || sweep <= 10) growing = !growing;
  }));

  @override
  void initState() {
    super.initState();
    ticker.start();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(widget.compact ? 36 : 48),
    painter: _ArcsPainter(widget.color, angle, sweep, widget.compact ? 2 : 6));
}

class _ArcsPainter extends CustomPainter {
  _ArcsPainter(this.color, this.angle, this.sweep, this.stroke);
  final double stroke;
  final Color color;
  final int angle;
  final int sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(2 * stroke);
    final brush = Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..strokeCap = StrokeCap.round;
    for (final start in [angle, angle + 180]) {
      canvas.drawArc(ring.shift(const Offset(2, 2)), start * pi / 180, sweep * pi / 180, false,
        brush..color = const Color(0x1a000000));
    }
    for (final start in [angle, angle + 180]) {
      canvas.drawArc(ring, start * pi / 180, sweep * pi / 180, false, brush..color = color);
    }
  }

  @override
  bool shouldRepaint(_ArcsPainter old) => color != old.color || stroke != old.stroke || angle != old.angle || sweep != old.sweep;
}
