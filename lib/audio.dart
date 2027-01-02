import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'reader_theme.dart' show readerSeekBar;

const _icons = {
  'changeSource': AssetImage('assets/navigation/exchange.png'),
  'play': Icons.play_arrow,
  'pause': Icons.pause,
  'timer': AssetImage('assets/navigation/timer_black_24dp.png'),
  'prev': Icons.skip_previous,
  'next': Icons.skip_next,
  'slower': Icons.fast_rewind,
  'faster': Icons.fast_forward,
  'chapters': AssetImage('assets/navigation/chapter_list.png'),
  'order': AssetImage('assets/navigation/play_mode_list_end_stop.png'),
  'repeatOne': AssetImage('assets/navigation/play_mode_single_loop.png'),
  'random': AssetImage('assets/navigation/play_mode_random.png'),
  'repeat': AssetImage('assets/navigation/play_mode_list_loop.png'),
};

class AudioView extends StatefulWidget {
  const AudioView({super.key, required this.config, required this.values, required this.send, required this.menu});
  final Map config, values;
  final Future<int?> Function(String, [Object?]) send;
  final VoidCallback menu;

  @override
  State<AudioView> createState() => _AudioViewState();
}

class _AudioViewState extends State<AudioView> {
  int? _drag;
  Map get _values => widget.values;

  @override
  void didUpdateWidget(AudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.values['track'] != _values['track']) _drag = null;
  }

  Future<void> _send(String action, [Object? value]) async {
    final minutes = await widget.send(action, value);
    if (action == 'timer' && mounted && minutes != null) _timer(minutes.clamp(0,180));
  }

  void _timer(int minutes) {
    final config = widget.config;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final String template = config['labels']['minutes'];
    showGeneralDialog<void>(
      context: context, barrierDismissible: true, barrierColor: Colors.transparent,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: Duration.zero,
      pageBuilder: (_, animation, secondary) => Align(alignment: Alignment.bottomCenter,
        // v1.3.1 opens 100 dp above the timer button's lower edge, 15 dp
        // above the navigation area. The normal popup is 62 dp tall.
        child: Padding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 53), child: Material(
          color: Color(config['card'] ?? (dark ? 0xff1c2233 : 0xffffffff)), borderRadius: BorderRadius.circular(14),
          child: StatefulBuilder(builder: (_, refresh) => Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(template.replaceFirst('%d', '$minutes'), style: TextStyle(
                color: dark ? Colors.white70 : const Color(0xa6000000), fontSize: 14, height: 22 / 14, letterSpacing: 0,
              )),
              readerSeekBar(Slider(value: minutes.toDouble(), max: 180, divisions: 180, activeColor: Color(config['accent']),
                inactiveColor: dark ? const Color(0x28ffffff) : const Color(0x28000000),
                onChanged: (v) {
                  refresh(() => minutes = v.round());
                  _send('minutes', minutes);
                }), height: 24),
            ]),
          )),
        )),
      ),
    );
  }

  String _time(int ms) {
    final s = ms ~/ 1000;
    String two(int n) => n.toString().padLeft(2, '0');
    return "${s >= 3600 ? '${s ~/ 3600}:' : ''}${two(s ~/ 60 % 60)}:${two(s % 60)}";
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final labels = c['labels'], icons = c['icons'] ?? _icons;
    final cover = _values['cover'] ?? c['fallback'];
    final int? track = _values['track'];
    final int duration = _values['duration'] ?? 0;
    final max = duration > 0 ? duration.toDouble() : 0.0;
    double position(int? ms) => (ms ?? 0).clamp(0, max).toDouble();
    final accent = Color(c['accent']);
    final scale = MediaQuery.devicePixelRatioOf(context);
    final seekPixels = (25 * scale).round();
    final night = Theme.of(context).brightness == Brightness.dark;
    final playing = _values['playing'] == true;
    final play = playing ? 'pause' : 'play';
    final int minutes = _values['minutes'] ?? 0;
    Widget icon(String key, [Color color = Colors.white, double size = 24]) => switch (icons[key]) {
      IconData data => Icon(data, color: color, size: size),
      // The playback assets are already white. A second srcIn pass can
      // leave bright lines along transparent edges on Android.
      AssetImage asset when c['icons'] == null && key != 'changeSource' && color == Colors.white =>
          ImageIcon(asset, useOriginalColors: true, size: size),
      AssetImage asset => ImageIcon(asset, color: color, size: size),
      final bytes => Image.memory(bytes, width: size, height: size, fit: BoxFit.contain,
          color: color, excludeFromSemantics: true),
    };
    Widget button(String action) {
      final enabled = _values[action] != false;
      final String key = action == 'mode' ? _values['mode'] ?? (c['icons'] == null ? 'order' : 'LIST_END_STOP') : action;
      return SizedBox.square(dimension: 46, child: IconButton(
        padding: const EdgeInsets.all(5), iconSize: 36, tooltip: labels[action],
        icon: icon(key, enabled ? Colors.white : const Color(0x3fffffff), 36),
        onPressed: enabled ? () => _send(action) : null,
      ));
    }
    Widget badge(Widget child) => Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Container(
      decoration: BoxDecoration(color: Color(night ? 0x63686868 : 0x63858585), borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.symmetric(horizontal: 6), child: child,
    )));
    return Material(type: MaterialType.transparency, textStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: Colors.white, fontSize: 14, height: 19 / 14, letterSpacing: 0,
    ),
      child: Stack(fit: StackFit.expand, children: [
        ColoredBox(color: Color(c['background'])),
        if (cover != null)
          ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
            child: Image.memory(cover, gaplessPlayback: true, fit: BoxFit.cover, excludeFromSemantics: true)),
        const ColoredBox(color: Color(0x50000000)),
        SafeArea(child: Column(children: [
          SizedBox(height: 56, child: Row(children: [
            SizedBox(width: 56, child: BackButton(color: Colors.white, onPressed: () => _send('back'))),
            const SizedBox(width: 16),
            Expanded(child: Text(_values['book'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, height: 1.5, fontWeight: FontWeight.w600, letterSpacing: 0))),
            if (labels['changeSource'] != null) IconButton(tooltip: labels['changeSource'], icon: icon('changeSource'), onPressed: () => _send('changeSource')),
            SizedBox(width: 40, child: Padding(padding: const EdgeInsets.only(right: 4),
              child: IconButton(tooltip: labels['more'], padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, color: Colors.white), onPressed: widget.menu))),
          ])),
          Expanded(child: Stack(children: [
            if (cover != null)
              Positioned.fill(bottom: 101, child: LayoutBuilder(builder: (_, bounds) {
                // ConstraintLayout rounds the centered artwork to whole pixels.
                final side = math.min(260.0, bounds.biggest.shortestSide);
                double inset(double size) => ((size - side) * scale / 2).round() / scale;
                return Align(alignment: Alignment.topLeft, child: Container(
                  width: side, height: side,
                  margin: EdgeInsets.only(left: inset(bounds.maxWidth), top: inset(bounds.maxHeight)),
                  foregroundDecoration: BoxDecoration(shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 2)),
                  // CircleImageView lets the artwork underlap the ring by one physical pixel.
                  padding: EdgeInsets.all(math.max(0, 2 - 1 / scale)),
                  child: ClipOval(child: Image.memory(cover, gaplessPlayback: true,
                      fit: BoxFit.cover, semanticLabel: labels['cover'])),
                ));
              })),
            Positioned(top: 16, left: 16, right: 16, child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (minutes > 0) badge(Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
                    children: [icon('timer'), Text('${minutes}m')])),
                const SizedBox(width: 8),
                if (_values['speed'] case final num speed) badge(Text("${speed.toStringAsFixed(1)}X")),
              ],
            )),
            Align(alignment: Alignment.bottomCenter, child: SingleChildScrollView(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsetsDirectional.only(start: 16), child: button('mode')),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Center(child: Text(_values['title'] ?? '', textAlign: TextAlign.center,
                    style: const TextStyle(height: 22 / 14)))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: LayoutBuilder(builder: (_, bounds) {
                  Widget timestamp(int ms) => ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: math.max(0, (bounds.maxWidth - 48) / 2)),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(_time(ms))),
                  );
                  return Row(children: [
                    timestamp(_drag ?? _values['position'] ?? 0),
                    // A 25 dp Android SeekBar uses integer division for its center.
                    Expanded(child: Transform.translate(
                      offset: Offset(0, seekPixels.isOdd ? -0.5 / scale : 0),
                      child: readerSeekBar(Slider(
                        key: ValueKey(track), max: max, activeColor: accent, inactiveColor: const Color(0x30ffffff),
                        secondaryTrackValue: position(_values['buffer']), secondaryActiveColor: accent.withAlpha(70),
                        value: position(_drag ?? _values['position']),
                        semanticFormatterCallback: (value) => _time(value.round()),
                        onChanged: (v) {
                          if (mounted && track == _values['track']) setState(() => _drag = v.round());
                        },
                        onChangeEnd: (v) {
                          if (!mounted || track != _values['track']) return;
                          final ms = v.round();
                          setState(() => _drag = null);
                          _send('seek', {'track': track, 'position': ms});
                        },
                      ), height: seekPixels / scale),
                    )),
                    timestamp(duration),
                  ]);
                })),
                SizedBox(height: 76, child: LayoutBuilder(builder: (_, box) => ClipRect(child: OverflowBox(
                  alignment: AlignmentDirectional.centerStart, minWidth: 364,
                  maxWidth: math.max(364.0, box.maxWidth),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(children: [
                      button('timer'), const Spacer(), button('slower'), const Spacer(), button('prev'),
                      SizedBox.square(dimension: 76, child: Stack(alignment: Alignment.center, children: [
                        Material(color: Colors.white, elevation: 2, shape: const CircleBorder(), child: Tooltip(
                          message: labels[play], triggerMode: TooltipTriggerMode.manual,
                          child: InkWell(customBorder: const CircleBorder(), onTap: () => _send(play),
                            onLongPress: () => _send('stop'), child: SizedBox.square(dimension: 56,
                              child: Center(child: icon(play, Colors.black)))),
                        )),
                        if (_values['loading'] == true) Positioned.fill(child: IgnorePointer(
                          child: CircularProgressIndicator(color: accent))),
                      ])),
                      button('next'), const Spacer(), button('faster'), const Spacer(), button('chapters'),
                    ]),
                  ),
                )))),
              ],
            ))),
          ])),
        ])),
      ]),
    );
  }
}
