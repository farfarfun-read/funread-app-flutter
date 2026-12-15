import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ChangeCoverGrid extends StatefulWidget {
  const ChangeCoverGrid({super.key});

  @override
  State<ChangeCoverGrid> createState() => _ChangeCoverGridState();
}

class _ChangeCoverGridState extends State<ChangeCoverGrid> {
  static const _channel = MethodChannel('funread/changeCover');
  Map? _config;
  List<Map> _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') setState(() => _rows = List<Map>.from(call.arguments));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final rows = await _channel.invokeListMethod<Map>('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _rows = rows!;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (config == null) return const SizedBox.shrink();
    const captionHeight = 1.25;
    final caption = (MediaQuery.textScalerOf(context).scale(16) * captionHeight).ceilToDouble();
    final density = MediaQuery.devicePixelRatioOf(context);
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: LayoutBuilder(builder: (context, bounds) {
        // CoverImageView.onMeasure truncates 7:5 in physical pixels.
        final width = ((bounds.maxWidth / 3 - 24).clamp(0.0, bounds.maxWidth) * density).round();
        final height = (width * 7 ~/ 5) / density;
        return GridView.builder(
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3, mainAxisExtent: height + caption + 32,
          ),
          itemCount: _rows.length,
          itemBuilder: (context, index) {
            final row = _rows[index];
            final params = {for (final key in ['name', 'author', 'origin', 'cover']) key: row[key]};
            return InkWell(
              onTap: () => _channel.invokeMethod<void>('select', {'url': row['url'], 'cover': row['cover']}),
              child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                SizedBox(width: double.infinity, height: height, child: Semantics(image: true, label: config['labels']['cover'],
                  child: IgnorePointer(child: AndroidView(
                    key: ValueKey((row['url'], row['cover'], row['name'], row['author'], row['origin'])),
                    viewType: 'funread/cover', creationParams: params, creationParamsCodec: const StandardMessageCodec(),
                  )),
                )),
                const SizedBox(height: 8),
                Text(row['source'], textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, height: captionHeight, letterSpacing: 0, color: Color(config['text']))),
              ])),
            );
          },
        );
      }),
    ));
  }
}
