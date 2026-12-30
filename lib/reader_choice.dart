import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'number_picker.dart';
import 'app_labels.dart';
import 'reader_theme.dart';

typedef ReaderChoiceItemBuilder = Widget Function(int index, Widget Function(String label, {bool enabled}) option);

Future<int?> readerChoice(BuildContext context, String title, List items, {
  Map? colors, int selected = -2, ReaderChoiceItemBuilder? itemBuilder,
}) {
  final scheme = Theme.of(context).colorScheme;
  final selector = selected == -2;
  return readerDialog<int>(
    context: context,
    builder: (dialog) => Dialog(
      insetPadding: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(width: 560, height: (title.isEmpty ? 8 : 64) + (selector ? 0 : 48) + 48.0 * items.length,
        child: ReaderChoiceList(
          selector: selector, itemBuilder: itemBuilder,
          config: {
            'text': colors?['text'] ?? scheme.onSurface.toARGB32(),
            'secondary': colors?['secondary'] ?? scheme.onSurfaceVariant.toARGB32(),
            'accent': colors?['accent'] ?? scheme.primary.toARGB32(),
            'background': colors?['dialog'] ?? colors?['background'] ?? scheme.surface.toARGB32(),
            'labels': {'cancel': context.label('dialog_cancel', '取消')},
            'title': title, 'items': items, 'selected': selected,
          },
          select: (index) => Navigator.pop(dialog, index),
        ),
      ),
    ),
  );
}

class ReaderChoicePanel extends StatefulWidget {
  const ReaderChoicePanel({super.key});

  @override
  State<ReaderChoicePanel> createState() => _ChoiceState();
}

class _ChoiceState extends State<ReaderChoicePanel> {
  static const _channel = MethodChannel('funread/readerChoice');
  TextEditingController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  final _config = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    if (config.containsKey('min')) {
      return ReaderNumberPicker(config: config, onResult: (value) {
        _channel.invokeMethod<void>(value is int ? 'pick' : 'cancel', value);
      });
    }
    final color = Color(config['text']);
    final accent = Color(config['accent']);
    final initial = config['initial'] as String?;
    if (initial != null) {
      final charsets = config['charsets'] as List?;
      final controller = _controller ??= TextEditingController(text: initial);
      final style = TextStyle(fontSize: 18, color: color, letterSpacing: 0);
      final singleAction = config['cancel'] == false;
      final field = InputDecorationThemeData(isDense: true,
        contentPadding: EdgeInsets.only(top: singleAction ? 11 : 12, bottom: singleAction ? 1 : 4),
        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)));
      final editor = Material(color: Color(config['background']), child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: EdgeInsets.fromLTRB(24, singleAction ? 21 : 20, 24, 0),
            child: Text(config['title'], style: TextStyle(fontSize: 20, color: color, letterSpacing: 0,
              height: 1.2, fontWeight: FontWeight.w500))),
          if (config['message'] != null)
            Padding(padding: const EdgeInsets.fromLTRB(24, 12, 24, 6),
              child: Text(config['message'], style: TextStyle(fontSize: 16, color: color, letterSpacing: 0))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
            child: charsets == null ? TextFormField(
              controller: controller,
              style: style, decoration: InputDecoration(hintText: config['hint']).applyDefaults(field),
            ) : DropdownMenu<String>(
              controller: controller, expandedInsets: EdgeInsets.zero, requestFocusOnTap: true,
              showTrailingIcon: false, enableFilter: true, enableSearch: false, hintText: config['hint'],
              inputDecorationTheme: field, textStyle: style,
              filterCallback: (entries, query) => entries.where(
                (entry) => entry.label.toLowerCase().startsWith(query.toLowerCase())).toList(),
              dropdownMenuEntries: [for (final name in charsets) DropdownMenuEntry<String>(value: name, label: name)],
            )),
          Padding(padding: EdgeInsetsDirectional.only(end: 12, top: singleAction ? 15 : 14), child: Row(
            mainAxisAlignment: MainAxisAlignment.end, children: [
              for (final key in [if (!singleAction) 'cancel', 'ok'])
                TextButton(
                  onPressed: () => key == 'ok' ? _channel.invokeMethod<void>('save', controller.text)
                      : _channel.invokeMethod<void>('cancel'),
                  child: Text((config['labels'][key] as String).toUpperCase(), style: TextStyle(color: accent)),
                ),
            ],
          )),
        ],
      )));
      if (charsets == null) return editor;
      return Stack(children: [
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque,
          onTap: () => _channel.invokeMethod<void>('cancel'))),
        Padding(padding: MediaQuery.viewInsetsOf(context), child: Center(
          child: FractionallySizedBox(widthFactor: .95, child: ClipRRect(
            borderRadius: BorderRadius.circular(12), child: editor)),
        )),
      ]);
    }
    return ReaderChoiceList(config: config, standalone: true, select: (index) =>
      _channel.invokeMethod<void>(index == null ? 'cancel' : 'pick', index));
  });
}

class ReaderChoiceList extends StatelessWidget {
  const ReaderChoiceList({super.key, required this.config, required this.select,
      this.selector = false, this.standalone = false, this.itemBuilder});

  final Map config;
  final ValueChanged<int?> select;
  final bool selector;
  final bool standalone;
  final ReaderChoiceItemBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final color = Color(config['text']);
    final accent = Color(config['accent']);
    final selected = config['selected'] as int;
    final radio = selected != -2;
    final items = config['items'] as List;
    final title = config['title'] as String;
    // The standalone host allocates 302/350 dp for five options. Its header
    // is 54 dp, while an in-app Android dialog uses 56 dp.
    final inset = standalone
        ? EdgeInsets.fromLTRB(24, radio ? 20 : 21, 24, radio ? 10 : 9)
        : const EdgeInsets.fromLTRB(24, 18, 24, 8);
    final heading = TextStyle(fontSize: 20, color: color, letterSpacing: 0,
        height: standalone ? 1.2 : 1.5, fontWeight: FontWeight.w500);
    final header = Padding(padding: inset, child: Text(title, style: heading));
    return Material(color: Color(config['background']), child: LayoutBuilder(builder: (context, bounds) {
      // A long translated title at accessibility sizes must not push all rows
      // out of the viewport. Keep normal headers pinned like AlertDialog.
      final metrics = TextPainter(
        text: TextSpan(text: title, style: DefaultTextStyle.of(context).style.merge(heading)),
        textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: (bounds.maxWidth - inset.horizontal).clamp(0, double.infinity));
      final scrollTitle = title.isNotEmpty && metrics.height + inset.vertical + (radio ? 104 : 48) > bounds.maxHeight;
      metrics.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title.isNotEmpty && !scrollTitle) header,
        Expanded(child: ListView.builder(padding: EdgeInsets.only(bottom: radio ? 0 : 8),
          itemCount: items.length + (scrollTitle ? 1 : 0), itemBuilder: (context, row) {
          if (scrollTitle && row == 0) return header;
          final index = scrollTitle ? row - 1 : row;
          Widget option(String label, {bool enabled = true}) => Semantics(
            checked: radio ? index == selected : null, inMutuallyExclusiveGroup: radio,
            child: InkWell(onTap: enabled ? () => select(index) : null,
              child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48),
                child: Padding(padding: EdgeInsets.symmetric(horizontal: radio ? 16 : 24),
                  child: Row(children: [
                    if (radio) ...[
                      SizedBox(width: 40, child: Icon(index == selected
                          ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: index == selected ? accent : Color(config['secondary']))),
                      const SizedBox(width: 16),
                    ],
                    Expanded(child: Text(label, style: radio
                        ? TextStyle(fontSize: 18, height: 24 / 18, color: color, letterSpacing: 0)
                        : readerOptionTextStyle(label, color))),
                  ])))));
          return itemBuilder?.call(index, option) ?? option(items[index]);
        })),
        if (radio) Align(alignment: AlignmentDirectional.centerEnd, child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 12, 4),
          child: TextButton(onPressed: () => select(null),
            child: Text((config['labels']['cancel'] as String).toUpperCase(),
                style: TextStyle(fontSize: 14, color: accent, letterSpacing: 0))),
        )),
      ]);
    }));
  }
}
