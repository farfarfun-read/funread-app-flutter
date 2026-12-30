import 'dart:async';

import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'reader_choice.dart';
import 'reader_theme.dart';

/// Controls for an existing read-aloud session. The timer belongs to the
/// active session until the user explicitly saves it as the default.
class NarrationPanel extends StatefulWidget {
  const NarrationPanel({
    super.key, required this.playing, required this.minutes, required this.followSystem, required this.speed,
    required this.background, required this.accent, required this.colors, required this.onToggle,
    required this.onStop, required this.onParagraph, required this.onChapter, required this.onTimer,
    required this.onSaveTimer, required this.onRate, required this.onContents, required this.onMenu,
    required this.onBackground, required this.onSettings,
  });

  final bool playing, followSystem;
  final int minutes, speed;
  final Color background, accent;
  final Map colors;
  final VoidCallback onToggle, onStop, onMenu, onContents, onSettings, onBackground;
  final ValueChanged<int> onParagraph, onChapter, onTimer, onSaveTimer;
  final Future<void> Function(bool followSystem, int speed) onRate;

  @override
  State<NarrationPanel> createState() => _NarrationPanelState();
}

class _NarrationPanelState extends State<NarrationPanel> {
  int? _minutes, _speed;
  bool _updating = false;
  Timer? _saved;

  @override
  void dispose() {
    _saved?.cancel();
    super.dispose();
  }

  void _saveTime(int minutes) {
    widget.onSaveTimer(minutes);
    _saved?.cancel();
    setState(() {
      _saved = Timer(const Duration(seconds: 2), () => setState(() => _saved = null));
    });
  }

  String _duration(int value) => context.label('timer_m', '%d 分钟').replaceFirst('%d', '$value');

  Future<void> _chooseTime() async {
    const times = [0, 5, 10, 15, 30, 60, 90, 180];
    final index = await readerChoice(context, '设定时间', times.map(_duration).toList(), colors: widget.colors);
    if (mounted && index != null) widget.onTimer(times[index]);
  }

  Future<void> _rate(bool followSystem, int speed) async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await widget.onRate(followSystem, speed);
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = ThemeData.estimateBrightnessForColor(widget.background) == Brightness.dark
        ? Colors.white : Colors.black87;
    final glyph = ink == Colors.white ? Colors.white : Colors.black;
    final text = TextStyle(fontSize: 14, height: 22 / 14, letterSpacing: 0, color: ink);
    final speed = _speed ?? widget.speed;
    final editable = !widget.followSystem && !_updating;
    final minutes = _minutes ?? widget.minutes;
    final follow = context.label('flow_sys', '跟随系统');
    final track = ink.withAlpha(40);
    Widget asset(String name, double size) => Image.asset('assets/navigation/$name.png',
        width: size, height: size, color: name == 'time_add_24dp' ? ink : glyph,
        fit: BoxFit.fill, excludeFromSemantics: true);
    Widget button(String label, Widget icon, VoidCallback? tap, {double width = 30}) => IconButton(
      tooltip: label, onPressed: tap, icon: icon, iconSize: 30, padding: EdgeInsets.zero,
      color: ink, disabledColor: ink,
      constraints: BoxConstraints.tightFor(width: width, height: 30),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );
    Widget chapter(String label, int step) => Flexible(child: InkWell(
      onTap: () => widget.onChapter(step),
      child: Padding(padding: const EdgeInsets.only(top: 9, bottom: 11), child: Text(
        label, textAlign: TextAlign.center, style: text, maxLines: 2, overflow: TextOverflow.ellipsis,
      )),
    ));
    Widget entry(String label, Widget icon, VoidCallback action) => Flexible(child: SizedBox(width: 60, child: InkWell(
      onTap: action,
      child: Padding(padding: const EdgeInsets.only(bottom: 7), child: Column(mainAxisSize: MainAxisSize.min, children: [
        IconTheme(data: IconThemeData(color: glyph, size: 20), child: icon),
        const SizedBox(height: 3),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.copyWith(fontSize: 12, height: 1.5)),
      ])),
    )));
    final controls = SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, bounds) {
          // Four 30 dp controls with 8 dp margins, split between the chapter
          // labels. Reduce their margins first on narrow displays.
          final width = ((bounds.maxWidth - 104) / 4).clamp(30.0, 46.0);
          return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            chapter(context.label('previous_chapter', '上一章'), -1),
            Row(mainAxisSize: MainAxisSize.min, children: [
              button(context.label('prev_sentence', '上一句'), Icon(Icons.skip_previous, color: glyph),
                  () => widget.onParagraph(-1), width: width),
              button(widget.playing ? context.label('pause', '暂停') : context.label('audio_play', '播放'),
                  Icon(widget.playing ? Icons.pause : Icons.play_arrow), widget.onToggle, width: width),
              button(context.label('stop', '停止'), const Icon(Icons.stop), widget.onStop, width: width),
              button(context.label('next_sentence', '下一句'), Icon(Icons.skip_next, color: glyph),
                  () => widget.onParagraph(1), width: width),
            ]),
            chapter(context.label('next_chapter', '下一章'), 1),
          ]);
        }),
        Padding(padding: const EdgeInsets.all(6), child: Row(children: [
          button(context.label('set_timer', '定时'), asset('time_add_24dp', 30), () => _saveTime(minutes)),
          Expanded(child: readerSeekBar(Slider(
            value: minutes.toDouble(), max: 180, divisions: 180, activeColor: widget.accent, inactiveColor: track,
            semanticFormatterCallback: (value) => _duration(value.round()),
            onChanged: (value) => setState(() => _minutes = value.round()),
            onChangeEnd: (value) {
              setState(() => _minutes = null);
              widget.onTimer(value.round());
            },
          ))),
          ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .38),
            child: InkWell(onTap: _chooseTime, child: Padding(
              padding: const EdgeInsets.only(bottom: 2), child: Text(_duration(minutes), style: text)))),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Wrap(
          alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text.rich(TextSpan(children: [
              TextSpan(text: context.label('read_aloud_speed', '朗读语速')),
              if (!widget.followSystem) TextSpan(text: ' ${((speed + 5) / 10).toStringAsFixed(1)}'),
            ]), style: text)),
            MergeSemantics(child: InkWell(
              onTap: _updating ? null : () => _rate(!widget.followSystem, widget.speed),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(follow, style: text))),
                SwitchTheme(data: readerSwitchTheme(widget.accent, ink == Colors.white), child:
                  ReaderSwitch(value: widget.followSystem,
                    onChanged: _updating ? null : (value) => _rate(value, widget.speed))),
              ]),
            )),
          ],
        )),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Row(children: [
          button(context.label('tts_speech_reduce', '语速减'), asset('speech_reduce', 30),
              editable && speed > 0 ? () => _rate(false, speed - 1) : null),
          Expanded(child: readerSeekBar(Slider(
            value: speed.toDouble(), max: 45, divisions: 45,
            activeColor: editable ? widget.accent : ink.withAlpha(67), inactiveColor: editable ? track : ink.withAlpha(17),
            semanticFormatterCallback: (value) => ((value + 5) / 10).toStringAsFixed(1),
            onChanged: editable ? (value) => setState(() => _speed = value.round()) : null,
            onChangeEnd: !editable ? null : (value) {
              setState(() => _speed = null);
              _rate(false, value.round());
            },
          ), disabledThumbBackground: widget.background)),
          button(context.label('tts_speech_add', '语速加'), asset('speech_add', 30),
              editable && speed < 45 ? () => _rate(false, speed + 1) : null),
        ])),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          entry(context.label('chapter_list', '目录'), asset('toc', 20), widget.onContents),
          entry(context.label('main_menu', '主菜单'), const Icon(Icons.menu), widget.onMenu),
          entry(context.label('to_backstage', '后台'), const Icon(Icons.visibility_off), widget.onBackground),
          entry(context.label('setting', '设置'), asset('settings', 20), widget.onSettings),
        ]),
      ]),
    );
    return Material(color: widget.background, elevation: 8, shadowColor: const Color(0xcc000000),
        surfaceTintColor: Colors.transparent, child: Stack(alignment: Alignment.center, children: [
      controls,
      // Like an Android toast, this feedback must not intercept panel taps.
      if (_saved != null) Positioned.fill(child: IgnorePointer(child: Center(child: Semantics(
        liveRegion: true, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
          child: const Text('保存设定时间成功！', style: TextStyle(color: Colors.white), textAlign: TextAlign.center),
        ),
      )))),
    ]));
  }
}
