import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'reader_cover.dart';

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
  bool _loading = false;

  void _update(Map data) {
    _rows = List<Map>.from(data['rows']);
    _loading = data['loading'];
  }

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'update') setState(() => _update(call.arguments));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await coverListConfig(_channel);
      if (!mounted) return;
      final state = (await _channel.invokeMapMethod('ready'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _update(state);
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
    final action = _loading ? 'stop' : 'refresh';
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      appBar: AppBar(
        primary: false, automaticallyImplyLeading: false, elevation: 5,
        title: Text(config['labels']['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: config['labels'][action], icon: ImageIcon(MemoryImage(config[action])),
            onPressed: () => _channel.invokeMethod('toggle', _loading)),
        ],
      ),
      primary: false,
      body: Column(children: [
        SizedBox(height: 2, child: _loading ? LinearProgressIndicator(color: Color(config['accent'])) : null),
        Expanded(child: LayoutBuilder(builder: (context, bounds) {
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
              return InkWell(
                onTap: () => _channel.invokeMethod<void>('select', {
                  'url': row['url'], 'cover': row['cover'], 'origin': row['origin'],
                }),
                child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                  SizedBox(width: double.infinity, height: height, child: Semantics(image: true, label: config['labels']['cover'],
                    child: ReaderCover.row(_channel, config, row),
                  )),
                  const SizedBox(height: 8),
                  Text(row['source'], textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, height: captionHeight, letterSpacing: 0, color: Color(config['text']))),
                ])),
              );
            },
          );
        })),
      ]),
    ));
  }
}
