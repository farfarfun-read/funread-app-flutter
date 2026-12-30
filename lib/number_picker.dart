import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

Future<Object?> showNumberPicker(BuildContext context, Map theme, Map options) {
  final ink = options['ink'] == true;
  final config = {...theme, ...options};
  return readerDialog<Object>(
    context: context,
    barrierColor: ink ? Colors.transparent : const Color(0x99000000),
    animationStyle: ink ? AnimationStyle.noAnimation : null,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 5),
      backgroundColor: Color(config['background']),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ink ? 0 : 12)),
      elevation: ink ? 0 : 24, clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints.tightFor(width: 560, height: 282),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ReaderNumberPicker(config: config, onResult: (result) {
          if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, result);
        })),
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
  int _offset = 0;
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
    final text = Color(config['text']);
    final dim = config['ink'] == true ? Color(config['secondary']) : text.withValues(alpha: .42);
    final accent = Color(config['accent']);
    int value() {
      if (!_editing || _field.text.isEmpty) return min + (initial - min + _offset + _index) % count;
      // The formatter only admits digits. A number too long to parse is above the limit.
      return (int.tryParse(_field.text) ?? max).clamp(min, max).toInt();
    }
    int valueAt(int index) => min + (value() - min + index - _index) % count;
    void select(int index) => setState(() {
      // Rebase the visible wheel on the edit without jumping billions of rows.
      if (_editing) _offset = value() - initial - _index;
      _editing = false;
      _index = index;
    });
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
      _field.text = value().toString();
      _field.selection = TextSelection(baseOffset: 0, extentOffset: _field.text.length);
      setState(() => _editing = true);
    }
    Widget button(String method, String label) => TextButton(onPressed: () => answer(method),
      child: Text(label.toUpperCase(), style: TextStyle(color: accent)));
    final wheel = Center(child: SizedBox(width: max <= 9999 && min >= 0 ? 64 : 132, height: 180,
      child: Stack(alignment: Alignment.center, children: [
        IgnorePointer(child: Container(height: 52, decoration: BoxDecoration(border: Border.symmetric(
          horizontal: BorderSide(width: 2, color: text.withValues(alpha: .6)))))),
        Semantics(value: value().toString(), onIncrease: () => move(_index + 1),
          increasedValue: valueAt(_index + 1).toString(), decreasedValue: valueAt(_index - 1).toString(),
          onDecrease: () => move(_index - 1), onTap: edit, excludeSemantics: true,
          child: ListWheelScrollView.useDelegate(
            controller: _wheel, itemExtent: 60, diameterRatio: 3,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: select,
            childDelegate: ListWheelChildBuilderDelegate(builder: (context, index) =>
              GestureDetector(behavior: HitTestBehavior.opaque,
                onTap: () => index == _index ? edit() : move(index),
                child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(valueAt(index).toString(),
                  style: TextStyle(fontSize: 14, height: 1.35, color: index == _index ? text : dim)))))),
          )),
        if (_editing) ColoredBox(color: Color(config['background']),
          child: TextField(controller: _field, autofocus: true, textAlign: TextAlign.center,
            keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => select(_index))),
      ])));
    final actions = Padding(padding: const EdgeInsets.fromLTRB(8, 4, 9, 4), child: Wrap(alignment: WrapAlignment.end,
      children: [
        if ((config['neutral'] as String?)?.isNotEmpty == true) button('reset', config['neutral']),
        for (final method in ['cancel', 'ok']) button(method, config['labels'][method]),
      ]));
    return ReaderTheme(config: config,
      buttonTextStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0),
      child: Material(color: Color(config['background']), child: LayoutBuilder(builder: (_, size) {
        const padding = EdgeInsets.fromLTRB(21, 20, 21, 0);
        final available = size.deflate(padding);
        final header = Padding(padding: padding,
          child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: available.maxWidth * 1.2),
              child: Text(config['title'], maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 18, height: 1.35, letterSpacing: 0, fontWeight: FontWeight.w500, color: text)))));
        // Keep the selected row and the action buttons reachable above the keyboard.
        return SingleChildScrollView(reverse: _editing, child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: size.maxHeight),
          child: IntrinsicHeight(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header, Expanded(child: SizedBox(height: 60, child: wheel)), actions,
          ]))));
      })));
  }
}
