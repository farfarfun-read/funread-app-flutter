import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class _ExportCheck extends CustomPainter {
  const _ExportCheck(this.checked, this.fill, this.border, this.accent, this.elapsed);
  final bool checked;
  final Color fill, border, accent;
  final double elapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final phase = (elapsed / 300).clamp(0.0, 1.0).toDouble();
    final radius = center.dx * (.8 + .4 * (phase - .5).abs());
    final paint = Paint()..color = checked ? fill : Color.lerp(fill, border, phase)!;
    canvas.drawCircle(center, radius, paint);
    if (!checked) {
      canvas.drawCircle(center, (center.dx - 3) * phase, paint..color = fill);
    } else if (elapsed > 300) {
      final tick = (Path()..moveTo(5, 9)..lineTo(9, 13)..lineTo(15, 7)).computeMetrics().first;
      canvas.drawPath(tick.extractPath(0, tick.length * (elapsed - 300) / 40), paint
        ..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round..color = accent);
    }
  }

  @override
  bool shouldRepaint(_ExportCheck old) => checked != old.checked || elapsed != old.elapsed ||
      fill != old.fill || border != old.border || accent != old.accent;
}

class ExportSectionPanel extends StatefulWidget {
  const ExportSectionPanel({super.key, required this.config, required this.preview, required this.save,
    required this.export, required this.cancel});
  final Map config;
  final Future<String> Function(String rule) preview;
  final Future<void> Function(String rule) save;
  final Future<bool> Function(String? scope, int size) export;
  final VoidCallback cancel;

  @override
  State<ExportSectionPanel> createState() => _ExportSectionState();
}

class _ExportSectionState extends State<ExportSectionPanel> {
  bool _all = false;
  bool _custom = true;
  bool _enabled = true;
  bool _error = false;
  bool _busy = false;
  Future<void>? _saving;
  String? _filename;
  String _size = '1';
  String _scope = '';
  String _helper = 'Variable: name, author, epubIndex';

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await (_saving ?? (_filename == null ? null : widget.save(_filename!)));
      if (!mounted) return;
      final ok = await widget.export(_all ? null : _scope, int.tryParse(_size) ?? 1);
      if (mounted && !ok) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final labels = config['labels'] as Map;
    final accent = Color(config['accent']);
    final color = Color(config['text']);
    final secondary = Color(config['secondary']);
    final checkFill = Color(config['checkFill']);
    final checkBorder = Color(config['checkBorder']);
    final labelStyle = TextStyle(color: _enabled ? accent : secondary, letterSpacing: 0);
    final floatingStyle = labelStyle.copyWith(fontSize: 16);
    final style = TextStyle(fontSize: 18, color: secondary, letterSpacing: 0, height: 1.33);
    final fieldStyle = style.copyWith(color: _enabled ? color : secondary);
    final filename = config['filename'] as String;
    Widget choice(bool all) {
      final checked = all ? _all : _custom;
      return Padding(padding: const EdgeInsetsDirectional.only(start: 2, top: 12),
        child: Semantics(checked: checked, child: InkWell(
          onTap: () => setState(() {
            final wasChecked = all ? _all : _custom;
            if (all) {
              _all = !wasChecked;
            } else {
              _custom = !wasChecked;
            }
            // Both Android checkboxes can be unchecked. Only checking one changes field state.
            if (!wasChecked) {
              _all = all;
              _custom = !all;
              _enabled = !all;
            }
          }),
          child: Row(children: [
            TweenAnimationBuilder<double>(
              key: ValueKey(checked),
              tween: Tween(begin: 0.0, end: 340.0), duration: const Duration(milliseconds: 340),
              builder: (_, elapsed, _) => CustomPaint(size: const Size.square(20),
                painter: _ExportCheck(checked, checkFill, checkBorder, accent, elapsed))),
            const SizedBox(width: 16),
            Expanded(child: Text(labels[all ? 'all' : 'custom'], style: style)),
          ]),
        )));
    }

    return Material(color: Color(config['background']), child: Column(children: [
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(labels['title'], style: style.copyWith(fontSize: 18, height: 1.17, color: color, fontWeight: FontWeight.w500))),
          const SizedBox(height: 18),
          choice(true),
          choice(false),
          const SizedBox(height: 12),
          Focus(onFocusChange: (focused) {
            if (!focused && mounted && !_busy && _filename != null) _saving ??= widget.save(_filename!);
          }, child: TextFormField(initialValue: filename, enabled: _enabled, style: fieldStyle,
            onChanged: (value) { _filename = value; _saving = null; },
            decoration: InputDecoration(labelText: labels['filename'], helperText: _helper,
              labelStyle: labelStyle, floatingLabelStyle: floatingStyle,
              helperStyle: TextStyle(color: secondary, letterSpacing: 0),
              suffixIcon: _enabled ? IconButton(tooltip: 'Execute script',
                icon: Transform.translate(offset: const Offset(4, 8), child: Icon(Icons.play_arrow, color: secondary)),
                onPressed: () async {
                  final value = await widget.preview(_filename ?? filename);
                  if (mounted) setState(() => _helper = value);
                }) : null))),
          const SizedBox(height: 12),
          TextFormField(initialValue: '1', enabled: _enabled, style: fieldStyle,
            onChanged: (value) => _size = value, keyboardType: TextInputType.number,
            maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: labels['size'], counterText: '',
              labelStyle: labelStyle, floatingLabelStyle: floatingStyle)),
          TextFormField(enabled: _enabled, style: fieldStyle,
            // The Chinese IME can commit full-width punctuation even for hardware keys.
            inputFormatters: [TextInputFormatter.withFunction((_, next) => next.composing.isCollapsed
                ? next.copyWith(text: next.text.replaceAll('－', '-').replaceAll('，', ',')) : next)],
            onChanged: (value) => setState(() {
              _scope = value;
              _error = false;
            }),
            decoration: InputDecoration(labelText: labels['scope'], hintText: '1-5,8,10-18',
              labelStyle: labelStyle, floatingLabelStyle: floatingStyle, errorText: _error ? labels['error'] : null)),
        ]))),
      Padding(padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4), child: Row(
        mainAxisAlignment: MainAxisAlignment.end, children: [
          for (final key in ['cancel', 'ok'])
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(72, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: _busy ? null : key == 'ok' ? _export : widget.cancel,
              child: Text((labels[key] as String).toUpperCase(), style: TextStyle(color: accent, letterSpacing: 0))),
        ])),
    ]));
  }
}
