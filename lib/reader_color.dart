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

Future<int?> pickReaderColor(BuildContext context, Map colors, String title, int color, {bool custom = false}) =>
    showDialog<int>(
      context: context,
      builder: (_) => ReaderColor(config: {
        ...colors, 'color': color, 'custom': custom,
        'labels': {'title': title, 'custom': '自定义', 'presets': '预设', 'ok': '确定',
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
  late Color _base;
  late HSVColor _hsv;
  late bool _custom;
  bool _busy = false;
  String? _error;

  Color get color => _hsv.toColor();
  String label(String name) => _config!['labels'][name];
  String hex(Color value) => value.toARGB32().toRadixString(16).substring(2).toUpperCase();

  @override
  String get restorationId => 'draft';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    if (_config != null) _restoreDraft();
  }

  void _restoreDraft() {
    _custom = bucket?.read<bool>('custom') ?? _config!['custom'];
    _base = Color(bucket?.read<int>('base') ?? _initial.toARGB32());
    _hsv = HSVColor.fromColor(_initial);
    _hsv = HSVColor.fromAHSV(1, bucket?.read<double>('hue') ?? _hsv.hue,
        bucket?.read<double>('saturation') ?? _hsv.saturation,
        bucket?.read<double>('brightness') ?? _hsv.value);
    _hex.text = bucket?.read<String>('hex') ?? hex(color);
  }

  void _saveDraft() {
    bucket?.write('custom', _custom);
    bucket?.write('base', _base.toARGB32());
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
    if (widget.config != null) {
      Navigator.pop(context, method == 'select' ? color.toARGB32() : null);
      return;
    }
    if (_busy) return;
    _busy = true;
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

  void _change(HSVColor next) {
    setState(() {
      _hsv = next;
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

  Widget _swatch(Color value, {bool shade = false}) {
    final selected = value.toARGB32() == color.toARGB32();
    return Tooltip(message: '#${hex(value)}', child: Semantics(selected: selected, button: true,
      child: GestureDetector(
        onTap: () {
          if (selected) {
            _invoke('select');
          } else {
            if (!shade) _base = value;
            _change(HSVColor.fromColor(value));
          }
        },
        child: Container(
          margin: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, color: value, border: Border.all(color: Colors.black12)),
          child: selected ? Icon(Icons.check, size: 19,
            color: value.computeLuminance() > .5 ? Colors.black : Colors.white) : null,
        ),
      )));
  }

  Widget _presets() {
    final colors = [for (final rgb in _palette) Color(0xff000000 | rgb)];
    for (final extra in [_base, _initial]) {
      if (!colors.contains(extra)) colors.insert(0, extra);
    }
    if (colors.length == 19) colors.add(Colors.black);
    Widget grid(int columns, List<Widget> cells) => GridView.count(
      shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
      crossAxisCount: columns, children: cells);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      grid(5, [for (final value in colors) _swatch(value)]),
      const Divider(),
      grid(6, [
        for (final amount in [.9, .7, .5, .333, .166, -.125, -.25, -.375, -.5, -.675, -.7, -.775])
          _swatch(Color.lerp(_base, amount > 0 ? Colors.white : Colors.black, amount.abs())!, shade: true),
      ]),
    ]);
  }

  Widget _picker() {
    final pure = HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();
    Widget axis(String name, double value, ValueChanged<double> change, List<Color> colors) {
      void set(double v) => change(v.clamp(0.0, 1.0));
      String percent(double v) => '${(v.clamp(0.0, 1.0) * 100).round()}%';
      return Semantics(label: label(name), value: percent(value), slider: true, excludeSemantics: true,
        increasedValue: percent(value + .01), decreasedValue: percent(value - .01),
        onIncrease: () => set(value + .01), onDecrease: () => set(value - .01),
        child: SizedBox(height: 38, child: Stack(alignment: Alignment.center, children: [
          Container(height: 16, decoration: BoxDecoration(gradient: LinearGradient(colors: colors))),
          SliderTheme(data: SliderTheme.of(context).copyWith(
            trackHeight: 0, thumbColor: Colors.white, overlayShape: SliderComponentShape.noOverlay),
            child: Slider(value: value, onChanged: set)),
        ])));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AspectRatio(aspectRatio: 1.6, child: LayoutBuilder(builder: (_, size) {
        void move(Offset p) => _change(_hsv
            .withSaturation((p.dx / size.maxWidth).clamp(0.0, 1.0))
            .withValue(1 - (p.dy / size.maxHeight).clamp(0.0, 1.0)));
        return GestureDetector(
          onPanDown: (e) => move(e.localPosition), onPanUpdate: (e) => move(e.localPosition),
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.white, pure])),
            child: DecoratedBox(decoration: const BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black])),
              child: Align(alignment: Alignment(2 * _hsv.saturation - 1, 1 - 2 * _hsv.value),
                child: Container(width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2), boxShadow: const [BoxShadow(blurRadius: 2)]))))));
      })),
      axis('hue', _hsv.hue / 360, (v) => _change(_hsv.withHue(v * 360)),
        [for (var i = 0; i <= 6; i++) HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor()]),
      axis('saturation', _hsv.saturation, (v) => _change(_hsv.withSaturation(v)), [Colors.white, pure]),
      axis('brightness', _hsv.value, (v) => _change(_hsv.withValue(v)), [Colors.black, _hsv.withValue(1).toColor()]),
      Row(children: [
        Expanded(child: ColoredBox(color: _initial, child: const SizedBox(height: 36))),
        const Icon(Icons.arrow_right),
        Expanded(child: GestureDetector(onTap: () => _invoke('select'),
          child: ColoredBox(color: color, child: const SizedBox(height: 36)))),
        const SizedBox(width: 12),
        SizedBox(width: 106, child: TextField(controller: _hex, onChanged: _input, autocorrect: false,
          inputFormatters: [TextInputFormatter.withFunction((old, next) =>
            RegExp(r'^#?[0-9a-fA-F]{0,6}$').hasMatch(next.text) ? next : old)],
          decoration: const InputDecoration(labelText: 'RGB', hintText: 'RRGGBB'))),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_config == null) {
      return _error == null ? const SizedBox.shrink() : Material(child: Center(
        child: TextButton(onPressed: () => _invoke('config'), child: Text(_error!))));
    }
    return ReaderTheme(config: _config!, child: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _invoke('cancel'))),
      Dialog(child: SizedBox(width: 328, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(alignment: AlignmentDirectional.centerStart, child: Semantics(
              namesRoute: true, header: true, child: Text(label('title'), style: const TextStyle(fontSize: 20)))),
            const SizedBox(height: 16),
            if (_error != null) Text(_error!),
            _custom ? _picker() : _presets(),
          ]))),
        Padding(padding: const EdgeInsets.all(8), child: OverflowBar(alignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => setState(() {
            _custom = !_custom;
            _base = color;
            _hex.text = hex(color);
            _saveDraft();
          }), child: Text(label(_custom ? 'presets' : 'custom'))),
          TextButton(onPressed: () => _invoke('select'), child: Text(label('ok'))),
        ])),
      ]))),
    ]));
  }
}
