import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

Future<Object?> showNumberPicker(BuildContext context, Map theme, Map options) {
  final ink = options['ink'] == true;
  return readerDialog<Object>(
    context: context,
    barrierColor: ink ? Colors.transparent : const Color(0x99000000),
    animationStyle: ink ? AnimationStyle.noAnimation : null,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ink ? 0 : 12)),
      elevation: ink ? 0 : 24, clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints.tightFor(width: 560, height: 282),
      child: ReaderNumberPicker(config: {...theme, ...options}, onResult: (result) {
        if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, result);
      }),
    ),
  );
}

class ReaderNumberPicker extends StatefulWidget {
  const ReaderNumberPicker({super.key, required this.config, required this.onResult});

  final Map config;
  final ValueChanged<Object?> onResult;

  @override
  State<ReaderNumberPicker> createState() => _NumberPickerState();
}

class _NumberPickerState extends State<ReaderNumberPicker> {
  final _wheel = FixedExtentScrollController();
  final _field = TextEditingController();
  int _index = 0;
  bool _editing = false;
  bool _answered = false;

  @override
  void dispose() {
    _wheel.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final int min = config['min'], max = config['max'], initial = config['value'];
    final count = max - min + 1;
    int valueAt(int index) => min + (initial - min + index) % count;
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    int value() {
      final input = _editing ? int.tryParse(_field.text) : null;
      return input == null ? valueAt(_index) : input.clamp(min, max).toInt();
    }
    void answer(String method) {
      if (_answered) return;
      _answered = true;
      FocusManager.instance.primaryFocus?.unfocus();
      widget.onResult(switch (method) { 'ok' => value(), 'reset' => 'reset', _ => null });
    }
    void move(int index) {
      _wheel.animateToItem(index, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
    }
    void edit() {
      _field.text = valueAt(_index).toString();
      _field.selection = TextSelection(baseOffset: 0, extentOffset: _field.text.length);
      setState(() => _editing = true);
    }
    Widget button(String method, String label) => TextButton(onPressed: () => answer(method),
      child: Text(label.toUpperCase(), style: TextStyle(color: accent)));
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(22, 20, 22, 0), child: LayoutBuilder(
          builder: (context, size) => FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: size.maxWidth * 1.2), child: Text(config['title'],
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, height: 1.35, letterSpacing: 0, fontWeight: FontWeight.w500, color: text)))),
        )),
        Expanded(child: Center(child: SizedBox(width: max <= 9999 && min >= 0 ? 64 : 132, height: 180,
          child: Stack(alignment: Alignment.center, children: [
            IgnorePointer(child: Container(height: 52, decoration: BoxDecoration(border: Border.symmetric(
              horizontal: BorderSide(width: 2, color: text.withValues(alpha: .54)))))),
            Semantics(value: valueAt(_index).toString(), onIncrease: () => move(_index + 1),
              increasedValue: valueAt(_index + 1).toString(), decreasedValue: valueAt(_index - 1).toString(),
              onDecrease: () => move(_index - 1), onTap: edit, excludeSemantics: true,
              child: ListWheelScrollView.useDelegate(
                controller: _wheel, itemExtent: 60, diameterRatio: 3,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: (i) => setState(() => _index = i),
                childDelegate: ListWheelChildBuilderDelegate(builder: (context, index) =>
                  GestureDetector(behavior: HitTestBehavior.opaque,
                    onTap: () => index == _index ? edit() : move(index),
                    child: Center(child: Text(valueAt(index).toString(), style: TextStyle(
                      fontSize: 14, color: index == _index ? text : Color(config['secondary'])))))),
              )),
            if (_editing) ColoredBox(color: Color(config['background']),
              child: TextField(controller: _field, autofocus: true, textAlign: TextAlign.center,
                keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) {
                  _wheel.jumpToItem(value() - initial);
                  setState(() => _editing = false);
                })),
          ])))),
        Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: Wrap(alignment: WrapAlignment.end,
          children: [
            if ((config['neutral'] as String?)?.isNotEmpty == true) button('reset', config['neutral']),
            for (final method in ['cancel', 'ok']) button(method, config['labels'][method]),
          ])),
      ])));
  }
}
