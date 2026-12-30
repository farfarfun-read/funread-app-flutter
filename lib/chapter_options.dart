import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_labels.dart';
import 'reader_theme.dart';

class ChapterOptionsPanel extends StatefulWidget {
  const ChapterOptionsPanel({
    super.key, required this.colors, required this.first, required this.value,
    required this.save, this.enabled, this.date,
  });

  final Map colors;
  final int first, value;
  final bool? enabled;
  final DateTime? date;
  final Future<void> Function(int? first, int? value, bool enabled, DateTime date) save;

  @override
  State<ChapterOptionsPanel> createState() => _ChapterOptionsState();
}

class _ChapterOptionsState extends State<ChapterOptionsPanel> {
  late bool _enabled = widget.enabled ?? false;
  late DateTime _date = widget.date ?? DateTime.now();
  late int? _first = widget.first;
  late int? _value = widget.value;
  bool _busy = false;
  String? _error;

  Future<void> _pickDate() async {
    final result = await showDatePicker(
      context: context, initialDate: _date,
      firstDate: _date.year < 1900 ? _date : DateTime(1900),
      lastDate: _date.year > 2100 ? _date : DateTime(2100, 12, 31),
    );
    if (mounted && result != null) setState(() => _date = result);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.save(_first, _value, _enabled, _date);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final simulation = widget.enabled != null;
    final accent = Color(c['accent']);
    final text = TextStyle(color: Color(c['text']), fontSize: 16, height: 22 / 16, letterSpacing: 0);
    Widget number(bool first) => SizedBox(width: simulation ? (first ? 47 : 42) : 60,
      child: TextFormField(
        initialValue: (first ? widget.first : widget.value).toString(),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
        decoration: InputDecoration(
          hintText: first ? context.label('start', '开始') : simulation ? '3' : context.label('end', '结束'),
          isDense: true, border: const OutlineInputBorder(),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: Color(c['border'] ?? 0x63acacac))),
          contentPadding: simulation && !first ? const EdgeInsets.fromLTRB(7, 4, 3, 4)
              : const EdgeInsets.symmetric(horizontal: 5, vertical: 4)),
        textAlign: simulation && !first ? TextAlign.center : TextAlign.start,
        style: text.copyWith(fontSize: 14, height: 22 / 14), cursorColor: accent,
        onChanged: (s) {
          if (first) {
            _first = int.tryParse(s);
          } else {
            _value = int.tryParse(s);
          }
        },
      ));
    Widget row(String label, Widget child, {double height = 63, double width = 100}) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Row(children: [
        Flexible(child: ConstrainedBox(constraints: BoxConstraints(minWidth: width), child: Text(label, style: text))),
        child,
      ]),
    );
    Widget fields() {
      final first = row(context.label('start_chapter', '起始章节'), number(true));
      final label = context.label('daily_chapters', '日更章数');
      final media = MediaQuery.of(context);
      final fontSize = media.textScaler.scale(16);
      if (media.size.width - media.padding.horizontal < 72 + 47 + 42 + 8 * fontSize + 8) {
        return Column(children: [first, row(label, number(false), width: 69)]);
      }
      return Row(children: [
        SizedBox(width: 147, child: first),
        Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          // Keep the same line height as the start label on narrow displays.
          // The Android row clips the first character at 320 dp.
          Flexible(child: SizedBox(height: media.textScaler.scale(22),
            child: FittedBox(fit: BoxFit.fill, child: Text(label, style: text)))),
          const SizedBox(width: 5), number(false),
        ])),
      ]);
    }
    return PopScope<bool>(canPop: !_busy, child: ReaderTheme(config: c, child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(vertical: 24),
      backgroundColor: Color(c['background']),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titlePadding: const EdgeInsets.fromLTRB(24, 23, 24, 1),
      title: Text(simulation ? context.label('simulated_reading', '模拟追读') : context.label('offline_cache', '离线缓存'),
          style: text.copyWith(fontSize: 20, height: 1.2, fontWeight: FontWeight.w500)),
      contentPadding: EdgeInsets.zero,
      content: SizedBox(width: 560, child: AbsorbPointer(absorbing: _busy, child: Column(children: [
        if (simulation) Padding(padding: const EdgeInsets.fromLTRB(36, 20, 36, 21),
          child: Column(children: [
            row(context.label('switch_on', '开关'), Switch(value: _enabled, activeThumbColor: accent,
              onChanged: (value) => setState(() => _enabled = value)), height: 60, width: 90),
            ConstrainedBox(constraints: const BoxConstraints(minHeight: 64), child: Wrap(
              runAlignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 100, child: Text(context.label('start_from', '开始日期'), style: text)),
              InkWell(onTap: _pickDate, child: Container(
                width: 139, margin: const EdgeInsets.only(left: 4, right: 5), padding: const EdgeInsets.only(top: 7, bottom: 4),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Color(c['secondary'] ?? 0x80000000)))),
                child: Text(_date.toIso8601String().split('T').first, style: text),
              )),
            ])),
            fields(),
          ]),
        ) else Padding(padding: const EdgeInsets.all(16), child: Wrap(
          alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5, runSpacing: 8, children: [
            Text(context.label('chapter', '章'), style: text), number(true),
            Text(context.label('to', '至'), style: text), number(false),
          ],
        )),
        if (_error != null) Text(_error!),
      ]))),
      actionsPadding: simulation ? const EdgeInsets.fromLTRB(12, 5, 12, 3)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      buttonPadding: EdgeInsets.zero,
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: _busy ? null : _save, child: Text(context.label('dialog_confirm', '确定'))),
      ],
    )));
  }
}
