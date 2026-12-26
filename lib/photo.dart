import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PhotoPanel extends StatefulWidget {
  const PhotoPanel({super.key});

  @override
  State<PhotoPanel> createState() => _PhotoState();
}

class _PhotoState extends State<PhotoPanel> {
  static const _channel = MethodChannel('funread/photo');
  late Future<Map> _image;
  List<double>? _matrix;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'matrix') {
        setState(() => _matrix = (call.arguments as List).cast<double>());
      }
    });
    _image = _load();
  }

  Future<Map> _load() async {
    final config = (await _channel.invokeMapMethod('config'))!;
    config.addAll((await _channel.invokeMapMethod('image'))!);
    return config;
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _image,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Icon(Icons.broken_image_outlined));
      final data = snapshot.data;
      final m = _matrix;
      if (data == null || m == null) return const SizedBox.shrink();
      final ratio = MediaQuery.devicePixelRatioOf(context);
      // The Android gesture detector reports matrix translations in physical pixels.
      final transform = Matrix4.identity()
        ..setEntry(0, 0, m[0])..setEntry(0, 1, m[1])..setEntry(0, 3, m[2] / ratio)
        ..setEntry(1, 0, m[3])..setEntry(1, 1, m[4])..setEntry(1, 3, m[5] / ratio);
      return ColoredBox(color: Color(data['background']), child: ClipRect(child: Stack(children: [
        Positioned(left: 0, top: 0, width: data['width'] / ratio, height: data['height'] / ratio,
          child: Transform(transform: transform, child: Image.memory(data['bytes'],
            fit: BoxFit.fill, filterQuality: FilterQuality.low, excludeFromSemantics: true,
            frameBuilder: (_, child, frame, _) => frame == null ? const SizedBox.shrink()
                : Semantics(image: true, label: data['labels']['preview'], child: child),
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)))),
      ])));
    },
  );
}
