import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'file_manager.dart';
import 'photo.dart' show rgbaPng;
import 'reader_theme.dart';

typedef _Frame = ({Uint8List data, int width, int height, int stride, bool gallery});

String? _read(_Frame frame) =>
    scanCode(frame.data, frame.width, frame.height, frame.stride, gallery: frame.gallery);

Uint8List _sourcePixels(String text) {
  final gray = qrPixels(text, source: true);
  final pixels = Uint8List(gray.length * 4);
  for (var i = 0; i < gray.length; i++) {
    final offset = i * 4;
    pixels[offset] = pixels[offset + 1] = pixels[offset + 2] = gray[i];
    pixels[offset + 3] = 255;
  }
  return pixels;
}

Future<Uint8List> sourceQrPng(String text) async {
  if (text.length > 2953) throw const FormatException('二维码内容过长');
  return rgbaPng(await compute(_sourcePixels, text), 640, 640);
}

Future<String?> scanImageCode(Uint8List data) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(data);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (width <= 480 && height <= 640) return const ui.TargetImageSize();
      return width * 640 > height * 480
          ? const ui.TargetImageSize(width: 480)
          : const ui.TargetImageSize(height: 640);
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (raw == null) return null;
      return await compute(_read, (
        data: raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
        width: image.width,
        height: image.height,
        stride: image.width * 4,
        gallery: true,
      ));
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<String?> scanText(BuildContext context, Map colors) {
  return Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (route) => QrActions(
        config: {
          ...colors,
          'labels': const {
            'title': '扫一扫',
            'gallery': '相册',
            'permission': '无法打开相机，请检查权限',
            'retry': '重试',
            'torch': '闪光灯',
          },
        },
        pickImage: () async {
          final file = await pickArtwork(route, colors);
          if (file == null) return null;
          if (await file.length() > 20 << 20) throw const FormatException('图片过大');
          return file.readAsBytes();
        },
        finish: (value) => Navigator.pop(route, value),
      ),
    ),
  );
}

class QrActions extends StatefulWidget {
  const QrActions({super.key, required this.config, required this.pickImage, required this.finish});
  final Map config;
  final Future<Uint8List?> Function() pickImage;
  final ValueChanged<String?> finish;

  @override
  State<QrActions> createState() => _QrActionsState();
}

class _QrActionsState extends State<QrActions> with WidgetsBindingObserver {
  final _preview = GlobalKey<_CameraState>();
  bool _active = true;
  bool _picking = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      setState(() => _active = state == AppLifecycleState.resumed);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _finish(String? text, {bool back = false}) async {
    if (_finished || !mounted) return;
    final camera = _preview.currentState;
    setState(() => _finished = true);
    await camera?.close();
    if (!mounted) return;
    widget.finish(back ? null : text);
  }

  Future<void> _gallery() async {
    if (_picking || _finished) return;
    final camera = _preview.currentState;
    setState(() => _picking = true);
    try {
      await camera?.close();
      if (!mounted || _finished) return;
      final data = await widget.pickImage();
      if (data != null && mounted && !_finished) {
        final value = await scanImageCode(data);
        if (value == null) throw const FormatException('图片中未识别到二维码');
        await _finish(value);
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final primary = config['ink'] == true ? Colors.white : Color(config['primary']);
    final light = readerBrightness(primary) == Brightness.light;
    final color = light ? Colors.black87 : Colors.white;
    final labels = config['labels'];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _finish(null, back: true);
      },
      child: Material(
        color: primary,
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: kToolbarHeight,
                child: Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: BackButton(
                        color: light ? Colors.black54 : Colors.white70,
                        onPressed: () => _finish(null, back: true),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          labels['title'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _picking ? null : _gallery,
                      child: Text(
                        (labels['gallery'] as String).toUpperCase(),
                        style: TextStyle(
                          color: color,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: Colors.black,
                  child: SizedBox.expand(
                    child: Platform.isAndroid && _active && !_picking && !_finished
                        ? _Camera(
                            key: _preview,
                            labels: labels,
                            onCode: (text) {
                              if (_active && !_picking) _finish(text);
                            },
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Camera extends StatefulWidget {
  const _Camera({super.key, required this.labels, required this.onCode});

  final Map labels;
  final ValueChanged<String> onCode;

  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  CameraController? _camera;
  static Future<void>? _closing;
  bool _closed = false;
  bool _failed = false;
  bool _busy = false;
  double _zoom = 1;
  double _initial = 1;
  double _maximum = 1;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      await _closing;
      if (!mounted || _closed) return;
      final cameras = await availableCameras();
      if (!mounted || _closed) return;
      if (cameras.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      final lens = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final camera = _camera = CameraController(
        lens,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (!mounted || _closed) return;
      await camera.startImageStream(_frame);
      if (!mounted || _closed) return;
      setState(() {});
      try {
        _maximum = await camera.getMaxZoomLevel();
      } on CameraException {
        _maximum = 1;
      }
    } on CameraException {
      if (mounted && !_closed) setState(() => _failed = true);
    }
  }

  Future<void> _frame(CameraImage image) async {
    if (!mounted || _closed || _busy || image.planes.isEmpty) return;
    _busy = true;
    try {
      final y = image.planes.first;
      final code = await compute(_read, (
        data: y.bytes,
        width: image.width,
        height: image.height,
        stride: y.bytesPerRow,
        gallery: false,
      ));
      if (mounted && !_closed && code != null) widget.onCode(code);
    } finally {
      _busy = false;
    }
  }

  Future<void> close() {
    _closed = true;
    final camera = _camera;
    _camera = null;
    if (camera == null) return _closing ?? Future.value();
    return _closing = _release(camera);
  }

  Future<void> _release(CameraController camera) async {
    try {
      try {
        if (camera.value.isStreamingImages) await camera.stopImageStream();
      } finally {
        await camera.dispose();
      }
    } on Exception catch (error) {
      debugPrint('Camera release: $error');
    }
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: TextButton(
          onPressed: () async {
            setState(() => _failed = false);
            await close();
            if (mounted) {
              _closed = false;
              await _open();
            }
          },
          child: Text('${widget.labels['permission']}\n${widget.labels['retry']}', textAlign: TextAlign.center),
        ),
      );
    }
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) return const SizedBox.shrink();
    final preview = camera.value.previewSize!;
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: GestureDetector(
            onScaleStart: (_) => _initial = _zoom,
            onScaleUpdate: (event) async {
              if (event.pointerCount < 2 || _maximum <= 1) return;
              _zoom = (_initial * event.scale).clamp(1.0, _maximum);
              try {
                await camera.setZoomLevel(_zoom);
              } on CameraException {
                _zoom = _initial;
              }
            },
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: portrait ? preview.height : preview.width,
                height: portrait ? preview.width : preview.height,
                child: CameraPreview(camera),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: FractionallySizedBox(
            widthFactor: .8,
            heightFactor: .8,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(border: Border.all(color: Colors.white70, width: 2)),
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: const Alignment(0, .8),
          child: IconButton.filledTonal(
            tooltip: widget.labels['torch'],
            icon: Icon(camera.value.flashMode == FlashMode.torch ? Icons.flashlight_off : Icons.flashlight_on),
            onPressed: () async {
              try {
                await camera.setFlashMode(
                  camera.value.flashMode == FlashMode.torch ? FlashMode.off : FlashMode.torch,
                );
                if (mounted) setState(() {});
              } on CameraException {
                // Some front-facing cameras have no torch. Keep the preview available.
              }
            },
          ),
        ),
      ],
    );
  }
}
