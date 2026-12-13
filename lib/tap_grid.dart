import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/tapGrid');

class TapGridScreen extends StatefulWidget {
  const TapGridScreen({super.key});

  @override
  State<TapGridScreen> createState() => _TapGridScreenState();
}

class _TapGridScreenState extends State<TapGridScreen> {
  Map? _config;
  List<String> _cells = [];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        setState(() => _cells[call.arguments['index']] = call.arguments['title']);
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _cells = List<String>.from(config['cells']);
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Material(color: Colors.transparent,
        child: Center(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh))));
    }
    if (_config == null) return const SizedBox.shrink();
    final labels = _config!['labels'];
    Widget card(Widget child) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: Color(_config!['card']),
        textStyle: const TextStyle(color: Colors.white, fontSize: 14),
        borderRadius: BorderRadius.circular(3), clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
    // LinearLayout gives each weighted child an integer share of the remaining pixels.
    final density = MediaQuery.devicePixelRatioOf(context);
    List<double> thirds(double extent) {
      final pixels = (extent * density).round();
      final first = pixels ~/ 3;
      final second = (pixels - first) ~/ 2;
      return [first / density, second / density, extent - (first + second) / density];
    }
    Widget cell(int index) => card(InkWell(
      onTap: () => _channel.invokeMethod('select', index),
      child: Center(child: Text(_cells[index], textAlign: TextAlign.center)),
    ));
    return Padding(padding: const EdgeInsets.all(3), child: Column(children: [
      card(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          Expanded(child: Text(labels['title'])),
          InkWell(onTap: () => _channel.invokeMethod('close'),
            child: Icon(Icons.close, color: Colors.white, semanticLabel: labels['close'])),
        ]),
      )),
      Expanded(child: LayoutBuilder(builder: (context, constraints) {
        final widths = thirds(constraints.maxWidth);
        final heights = thirds(constraints.maxHeight);
        return Column(children: [
          for (var row = 0; row < 3; row++)
            SizedBox(height: heights[row], child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var col = 0; col < 3; col++) SizedBox(width: widths[col], child: cell(row * 3 + col)),
            ])),
        ]);
      })),
    ]));
  }
}
