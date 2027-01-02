import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/readerColor');
const _palette = [
  0xf44336, 0xe91e63, 0xff2c93, 0x9c27b0, 0x673ab7,
  0x3f51b5, 0x2196f3, 0x03a9f4, 0x00bcd4, 0x009688,
  0x4caf50, 0x8bc34a, 0xcddc39, 0xffeb3b, 0xffc107,
  0xff9800, 0x795548, 0x607d8b, 0x9e9e9e,
];
const _tints = [.9, .7, .5, .333, .166, -.125, -.25, -.375, -.5, -.675, -.7, -.775];

Color _tint(Color base, double amount) {
  final argb = base.toARGB32();
  final target = amount > 0 ? 255 : 0;
  int mix(int shift) {
    final channel = (argb >> shift) & 255;
    // ColorPickerDialog rounds a signed channel difference, with ties towards positive infinity.
    return channel + ((target - channel) * amount.abs() + .5).floor();
  }
  return Color.fromARGB(argb >> 24, mix(16), mix(8), mix(0));
}

Future<int?> pickReaderColor(BuildContext context, Map colors, int color, {bool custom = false}) =>
    readerDialog<int>(
      context: context,
      builder: (_) => ReaderColor(config: {
        ...colors, 'color': color, 'custom': custom,
        'labels': {'title': '选择颜色', 'custom': '自定义颜色', 'presets': '预置颜色', 'ok': '确认',
          'brightness': '亮度', 'hue': '色相', 'saturation': '饱和度'},
      }),
    );

class ReaderColor extends StatefulWidget {
  const ReaderColor({super.key, this.config});
  final Map? config;

  @override
  State<ReaderColor> createState() => _ReaderColorState();
}

class _ReaderColorState extends State<ReaderColor> with RestorationMixin {
  final _hex = TextEditingController();
  Map? _config;
  late Color _initial;
  late Color _paletteColor;
  late Color _base;
  int? _shade;
  late HSVColor _hsv;
  late bool _custom;
  bool _busy = false;
  String? _error;

  Color get color => _hsv.toColor();
  String label(String name) => _config!['labels'][name];
  String hex(Color value) => (value.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  String get restorationId => 'draft';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    if (_config != null) _restoreDraft();
  }

  void _restoreDraft() {
    _custom = bucket?.read<bool>('custom') ?? _config!['custom'];
    _base = Color(bucket?.read<int>('base') ?? _initial.toARGB32());
    _paletteColor = Color(bucket?.read<int>('palette') ?? _base.toARGB32());
    _shade = bucket?.read<int>('shade');
    _hsv = HSVColor.fromColor(_initial);
    _hsv = HSVColor.fromAHSV(bucket?.read<double>('alpha') ?? _hsv.alpha, bucket?.read<double>('hue') ?? _hsv.hue,
        bucket?.read<double>('saturation') ?? _hsv.saturation,
        bucket?.read<double>('brightness') ?? _hsv.value);
    _hex.text = bucket?.read<String>('hex') ?? hex(color);
  }

  void _saveDraft() {
    bucket?.write('custom', _custom);
    bucket?.write('base', _base.toARGB32());
    bucket?.write('palette', _paletteColor.toARGB32());
    bucket?.write('shade', _shade);
    bucket?.write('alpha', _hsv.alpha);
    bucket?.write('hue', _hsv.hue);
    bucket?.write('saturation', _hsv.saturation);
    bucket?.write('brightness', _hsv.value);
    bucket?.write('hex', _hex.text);
  }

  @override
  void initState() {
    super.initState();
    if (widget.config case final Map config) {
      _config = config;
      _initial = Color(config['color']);
      _restoreDraft();
    } else {
      _invoke('config');
    }
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  Future<void> _invoke(String method) async {
    if (_busy || widget.config != null && ModalRoute.isCurrentOf(context) != true) return;
    _busy = true;
    if (widget.config != null) {
      Navigator.pop(context, method == 'select' ? color.toARGB32() : null);
      return;
    }
    try {
      if (method == 'config') {
        final config = (await _channel.invokeMapMethod(method))!;
        if (!mounted) return;
        setState(() {
          _config = config;
          _initial = Color(config['color'] | 0xff000000);
          _restoreDraft();
          _busy = false;
          _error = null;
        });
      } else {
        await _channel.invokeMethod<void>(method, method == 'select' ? color.toARGB32() & 0xffffff : null);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message ?? error.code;
        _busy = false;
      });
    }
  }

  void _change(HSVColor next, {int? shade}) {
    setState(() {
      _hsv = next;
      _shade = shade;
      _hex.text = hex(color);
      _saveDraft();
    });
  }

  void _input(String text) {
    final digits = text.replaceFirst('#', '');
    final value = digits.length == 3 ? digits.split('').map((d) => '0$d').join() : digits;
    setState(() => _hsv = HSVColor.fromColor(Color(0xff000000 | (int.tryParse(value, radix: 16) ?? 0))));
    _saveDraft();
  }

  Widget _swatch(Color value, {int? shade}) {
    // Multiple white and black shades can have identical RGB values.
    final sameColor = value.toARGB32() == color.toARGB32();
    final selected = shade == null ? _shade == null && sameColor : _shade == shade;
    return Tooltip(message: '#${hex(value)}', child: Semantics(selected: selected, button: true,
      child: GestureDetector(
        onTap: () {
          if (shade == null ? sameColor : selected) {
            _invoke('select');
          } else {
            if (shade == null) _base = value;
            _change(HSVColor.fromColor(value), shade: shade);
          }
        },
        child: Container(
          decoration: BoxDecoration(shape: BoxShape.circle, color: value, border: Border.all(color: const Color(0xff666666))),
          child: selected ? Icon(Icons.check, size: 30,
            color: value.computeLuminance() >= .65 || value.a * 255 <= 165 ? Colors.black : Colors.white) : null,
        ),
      )));
  }

  Widget _presets() {
    final alpha = _paletteColor.toARGB32() & 0xff000000;
    final colors = [for (final rgb in _palette) Color(alpha | rgb)];
    for (final extra in [_paletteColor, _initial]) {
      if (!colors.contains(extra)) colors.insert(0, extra);
    }
    if (colors.length == _palette.length) colors.add(Color(alpha));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      LayoutBuilder(builder: (_, size) {
        final columns = ((size.maxWidth + 4) / 62).floor().clamp(1, colors.length);
        final cell = size.maxWidth / columns;
        return Wrap(alignment: WrapAlignment.center, runSpacing: 8, children: [
          for (final value in colors)
            SizedBox(width: cell, height: 50, child: Padding(
              padding: EdgeInsets.only(left: (cell - 58).clamp(0, 8)),
              child: Center(child: SizedBox.square(dimension: 50, child: _swatch(value))))),
        ]);
      }),
      const Divider(height: 25),
      SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 4), child: Row(children: [
        for (final (index, amount) in _tints.indexed)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: SizedBox.square(dimension: 50,
            child: _swatch(_tint(_base, amount), shade: index))),
      ])),
    ]);
  }

  Widget _picker() {
    final pure = HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();
    const edge = Color(0xff666666);
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    final border = Border.all(color: edge, width: pixel);
    Widget axis(String name, double value, ValueChanged<double> change) {
      double limit(double v) => v.clamp(0.0, 1.0);
      String percent(double v) => '${(limit(v) * 100).round()}%';
      return Semantics(container: true, label: label(name), value: percent(value), slider: true,
        increasedValue: percent(value + .01), decreasedValue: percent(value - .01),
        onIncrease: () => change(limit(value + .01)), onDecrease: () => change(limit(value - .01)),
        child: const ColoredBox(color: Colors.transparent));
    }
    Widget surface(bool hue) => LayoutBuilder(builder: (_, bounds) {
      final width = bounds.maxWidth - pixel * 2, height = bounds.maxHeight - pixel * 2;
      if (width <= 0 || height <= 0) return const SizedBox.shrink();
      // ColorPickerView paints its cached gradient in the padded view's
      // coordinates and positions the tracker in the inner bitmap's bounds.
      final startX = 2 * (16 + pixel) / width, startY = 2 * (16 + pixel) / height;
      double position(double amount, double length) => pixel + (length * amount / pixel).floor() * pixel;
      void move(Offset point) {
        final y = (1 - (point.dy - pixel) / height).clamp(0.0, 1.0);
        _change(hue ? _hsv.withHue(y * 360)
            : _hsv.withSaturation(((point.dx - pixel) / width).clamp(0.0, 1.0)).withValue(y));
      }
      return GestureDetector(
        excludeFromSemantics: true, onPanDown: (e) => move(e.localPosition), onPanUpdate: (e) => move(e.localPosition),
        child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
          if (hue) ...[
            ColoredBox(color: edge, child: Padding(padding: EdgeInsets.all(pixel), child:
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.bottomCenter, end: Alignment.topCenter,
                // Adjacent one-pixel hue lines each cover half a sample.
                colors: [for (var i = 0; i <= 6; i++) HSVColor.fromAHSV(.75, i * 60.0, 1, 1).toColor()]))))),
            Positioned(left: pixel - 3, right: pixel - 3, top: position(1 - _hsv.hue / 360, height) - 3, height: 6,
              child: DecoratedBox(decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2), border: Border.all(color: edge, width: 2)))),
            axis('hue', _hsv.hue / 360, (v) => _change(_hsv.withHue(v * 360))),
          ] else ...[
            ColoredBox(color: edge, child: Padding(padding: EdgeInsets.all(pixel), child:
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment(startX - 1, 0), end: Alignment(startX + 1, 0), colors: [Colors.white, pure])),
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment(0, startY - 1), end: Alignment(0, startY + 1),
                  colors: const [Colors.transparent, Colors.black])))))),
            Positioned(left: position(_hsv.saturation, width) - 6, top: position(1 - _hsv.value, height) - 6,
              width: 12, height: 12, child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xffdddddd), width: 2)),
                child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all())))),
            Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: axis('saturation', _hsv.saturation, (v) => _change(_hsv.withSaturation(v)))),
              Expanded(child: axis('brightness', _hsv.value, (v) => _change(_hsv.withValue(v)))),
            ]),
          ],
        ]),
      );
    });
    Widget preview(Color value) => Container(height: 34, decoration: BoxDecoration(color: value, border: border));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(height: 283, child: Row(children: [
        Expanded(child: surface(false)), const SizedBox(width: 10), SizedBox(width: 30, child: surface(true)),
      ])),
      const SizedBox(height: 32),
      LayoutBuilder(builder: (_, bounds) {
        final sample = ((bounds.maxWidth - 124) / 2).clamp(0.0, 66.0);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: sample, child: preview(_initial)),
          const SizedBox(width: 32, height: 48, child: Icon(Icons.arrow_right_alt, size: 28)),
          SizedBox(width: sample, child: Semantics(button: true, label: '#${hex(color)}', child:
            GestureDetector(onTap: () => _invoke('select'), child: preview(color)))),
          const SizedBox(width: 16),
          Expanded(child: Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 12, height: 48, child: _hex.text.startsWith('#') ? null :
              const Align(alignment: Alignment(-1, .125), child: Text('#', style: TextStyle(fontFamily: 'monospace', fontSize: 14)))),
            Flexible(child: SizedBox(width: 110, child:
              TextField(controller: _hex, onChanged: _input, autocorrect: false,
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                textInputAction: TextInputAction.go,
                style: const TextStyle(fontSize: 18, height: 1.2, fontFamily: 'monospace', letterSpacing: 0),
                inputFormatters: [TextInputFormatter.withFunction((old, next) =>
                  RegExp(r'^#?[0-9a-fA-F]{0,6}$').hasMatch(next.text) ? next : old)],
                decoration: const InputDecoration(hintText: 'RRGGBB', isDense: true,
                  contentPadding: EdgeInsets.only(top: 6, bottom: 4))))),
          ]))),
        ]);
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_config == null) {
      return _error == null ? const SizedBox.shrink() : Material(child: Center(
        child: TextButton(onPressed: () => _invoke('config'), child: Text(_error!))));
    }
    return ReaderTheme(config: _config!,
      buttonTextStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
      child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _invoke('cancel'))),
      Dialog(insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
        child: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 17),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.only(left: 8), child:
              Align(alignment: AlignmentDirectional.centerStart, child: Semantics(
                namesRoute: true, header: true, child: Text(label('title'), style: const TextStyle(
                  fontSize: 20, height: 1.5, letterSpacing: 0, fontWeight: FontWeight.w500))))),
            const SizedBox(height: 16),
            if (_error != null) Text(_error!),
            _custom ? _picker() : _presets(),
          ]))),
        Padding(padding: const EdgeInsets.fromLTRB(16, 3, 12, 5), child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween, children: [
          TextButton(onPressed: () => setState(() {
            _custom = !_custom;
            _paletteColor = _base = color;
            _shade = null;
            _hex.text = hex(color);
            _saveDraft();
          }), child: Text(label(_custom ? 'presets' : 'custom'))),
          TextButton(onPressed: () => _invoke('select'), child: Text(label('ok'))),
        ])),
      ]))),
    ]));
  }
}
