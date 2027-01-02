import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _reservedKeys = {3, 4, 26, 67, 111};

Set<int> pageKeyCodes(Object? value) {
  if (value is! String || value.length > 1024) return {};
  return {
    for (final code in value.split(',').map(int.tryParse).whereType<int>())
      if (kAndroidToLogicalKey.containsKey(code) && !_reservedKeys.contains(code)) code,
  };
}

class PageKeysPanel extends StatefulWidget {
  const PageKeysPanel({super.key, required this.config, required this.onSave});
  final Map config;
  final ValueChanged<Map> onSave;

  @override
  State<PageKeysPanel> createState() => _PageKeysPanelState();
}

class _PageKeysPanelState extends State<PageKeysPanel> {
  late final _prev = TextEditingController(text: widget.config['prev']);
  late final _next = TextEditingController(text: widget.config['next']);

  KeyEventResult _record(TextEditingController field, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final code = kAndroidToLogicalKey.entries.where((pair) => pair.value == event.logicalKey).firstOrNull?.key;
    if (code == null || _reservedKeys.contains(code)) return KeyEventResult.ignored;
    final old = field.text;
    final value = old.isEmpty || old.endsWith(',') ? '$old$code' : '$old,$code';
    if (value.length <= 1024) {
      field.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _prev.dispose();
    _next.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final labels = config['labels'];
    final fg = Color(config['text']);
    final accent = Color(config['accent']);
    final secondary = Color(config['secondary']);
    Widget field(String key, TextEditingController controller) => Focus(
      onKeyEvent: (_, event) => _record(controller, event),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        // The idle line occupies the first pixel of the 2dp focus indicator.
        // Keep the input bounds fixed when the keyboard focus changes.
        child: Stack(children: [
          Positioned(left: 0, right: 0, bottom: 1,
            child: SizedBox(height: 1, child: ColoredBox(color: fg.withValues(alpha: .54)))),
          TextField(
            controller: controller,
            inputFormatters: [LengthLimitingTextInputFormatter(1024)],
            style: TextStyle(color: fg, fontSize: 18, height: 28 / 18, letterSpacing: 0),
            cursorColor: accent,
            decoration: InputDecoration(
              // TextInputLayout puts the floating label at the top of the field.
              isDense: true, contentPadding: const EdgeInsets.only(bottom: 3.5),
              labelText: labels[key], alignLabelWithHint: true,
              labelStyle: TextStyle(color: accent, letterSpacing: 0),
              floatingLabelStyle: TextStyle(fontSize: 16, color: accent, letterSpacing: 0),
              enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.transparent)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)),
            ),
          ),
        ]),
      ),
    );
    Widget button(String key, VoidCallback action) => Expanded(child: TextButton(
      onPressed: action,
      style: TextButton.styleFrom(
        foregroundColor: fg, backgroundColor: Color(config['button']),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, height: 1.35, letterSpacing: 0),
        padding: const EdgeInsets.symmetric(vertical: 5),
        minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Text(labels[key]),
    ));
    return Material(
      color: Color(config['background']),
      child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.fromLTRB(21, 21, 21, 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(labels['title'], style: TextStyle(color: secondary,
            fontSize: 18, letterSpacing: 0, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          field('prev', _prev),
          const SizedBox(height: 18),
          field('next', _next),
          const SizedBox(height: 17),
          Text(labels['help'], style: TextStyle(color: secondary, fontSize: 14, letterSpacing: 0, height: 1.4)),
          const SizedBox(height: 10),
          Row(children: [
            button('reset', () {
              _prev.clear();
              _next.clear();
            }),
            const SizedBox(width: 3),
            button('ok', () => widget.onSave({
              'prevKeyCodes': pageKeyCodes(_prev.text).join(','),
              'nextKeyCodes': pageKeyCodes(_next.text).join(','),
            })),
          ]),
        ]),
      )),
    );
  }
}
