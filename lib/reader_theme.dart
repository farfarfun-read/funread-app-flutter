import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';

Brightness readerBrightness(Color color) => colorLight(color.toARGB32()) ? Brightness.light : Brightness.dark;

class ReaderTheme extends StatelessWidget {
  const ReaderTheme({super.key, required this.config, required this.child, this.brightness = readerBrightness});

  final Map config;
  final Widget child;
  final Brightness Function(Color) brightness;

  @override
  Widget build(BuildContext context) {
    final background = Color(config['background']);
    final primary = Color(config['primary']);
    final navigation = Color(config['navigation'] ?? config['background']);
    final accent = Color(config['accent'] ?? config['primary']);
    final dark = brightness(primary) == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: navigation,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness:
            brightness(navigation) == Brightness.dark
                ? Brightness.light : Brightness.dark,
      ),
      child: Theme(
        data: ThemeData(
          brightness: brightness(background),
          primaryColor: primary,
          dividerColor: Color(config['divider'] ?? 0x8fe0e0e0),
          useMaterial3: false,
          textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accent)),
          popupMenuTheme: PopupMenuThemeData(
            color: background, position: PopupMenuPosition.under,
            shape: const RoundedRectangleBorder(),
            textStyle: TextStyle(fontSize: 14, color: Color(config['text'] ?? (dark ? 0xffffffff : 0xff212121))),
          ),
          switchTheme: SwitchThemeData(
            thumbColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return null;
              return states.contains(WidgetState.selected) ? accent : null;
            }),
            trackColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return null;
              return states.contains(WidgetState.selected) ? accent.withValues(alpha: .5) : null;
            }),
          ),
          appBarTheme: AppBarThemeData(
            backgroundColor: primary,
            foregroundColor: dark ? Colors.white : Colors.black87,
            toolbarHeight: kToolbarHeight,
            shadowColor: const Color(0x44000000),
            elevation: (config['elevation'] as num?)?.toDouble(),
            iconTheme: IconThemeData(color: dark ? Colors.white : Colors.black87),
          ),
        ),
        child: !config.containsKey('statusShade') ? child : Stack(
          fit: StackFit.passthrough,
          children: [
            child,
            if (config['statusShade'] case final int shade when shade != 0)
              Positioned(top: 0, left: 0, right: 0, height: MediaQuery.paddingOf(context).top,
                  child: IgnorePointer(child: ColoredBox(color: Color(shade)))),
            if (config['navigationShade'] case final int shade when shade != 0)
              Positioned(bottom: 0, left: 0, right: 0, height: MediaQuery.paddingOf(context).bottom,
                  child: IgnorePointer(child: ColoredBox(color: Color(shade)))),
          ],
        ),
      ),
    );
  }
}

Widget readerAlert(Map colors, String title, Widget content, List<Widget> actions, {bool opening = false}) =>
    ReaderTheme(config: colors, child: AlertDialog(
      scrollable: true,
      backgroundColor: Color(colors['background']),
      insetPadding: EdgeInsets.symmetric(horizontal: opening ? 0 : 8, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titlePadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
      title: Text(title),
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: Color(colors['text'])),
      contentTextStyle: TextStyle(fontSize: 16, height: 1.5, color: Color(colors['text'])),
      contentPadding: EdgeInsets.fromLTRB(24, 10, 24, opening ? 24 : 26),
      content: SizedBox(width: 480, child: content),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 12, 4),
      buttonPadding: EdgeInsets.zero,
      actions: actions,
    ));

// view_preference.xml uses a fixed gap between the title and its wrapping summary.
Widget preferenceRow(Map colors, String title, String summary, VoidCallback? tap, {
  Widget? leading, Widget? trailing, VoidCallback? hold, bool busy = false, Color? titleColor,
}) => MergeSemantics(child: InkWell(
  onTap: busy ? null : tap,
  onLongPress: busy ? null : hold,
  child: Container(
    constraints: const BoxConstraints(minHeight: 60),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(children: [
      if (leading != null) ...[
        SizedBox.square(dimension: 24, child: Padding(padding: const EdgeInsets.only(top: 1), child: leading)),
        const SizedBox(width: 16),
      ],
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Builder(builder: (context) {
          // Keep the 4 dp font padding outside the scaled title line.
          final size = MediaQuery.textScalerOf(context).scale(16);
          return Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, height: size > 0 ? 1.25 + 4 / size : null,
                  letterSpacing: 0, color: titleColor ?? Color(colors['text'])));
        }),
        if (summary.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(summary, style: TextStyle(fontSize: 13, letterSpacing: 0,
              height: summary.codeUnits.every((unit) => unit < 128) ? 1.38 : 1.5,
              color: switch (colors['background']) {
                0xfff6f7fb => const Color(0xff616670),
                0xff161b29 => const Color(0xffb3b3b3),
                _ => Color(colors['secondary']),
              })),
        ],
      ])),
      if (trailing != null) ...[const SizedBox(width: 8), trailing],
    ]),
  ),
));

class ReaderSearchField extends StatelessWidget {
  const ReaderSearchField({super.key, required this.config, required this.controller,
    this.onChanged, this.hint, this.focusNode, this.onSubmitted});

  final Map config;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final fg = readerBrightness(Color(config['primary'])) == Brightness.dark ? Colors.white : Colors.black87;
    final shade = readerBrightness(Color(config['background'])) == Brightness.dark
        ? const Color(0x10ffffff) : const Color(0x10000000);
    return Container(height: 30, padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
        decoration: BoxDecoration(color: shade, borderRadius: BorderRadius.circular(35),
          border: Border.all(color: shade, width: .5)),
        child: Row(children: [
          Expanded(child: TextField(
            controller: controller, onChanged: onChanged, textInputAction: TextInputAction.search,
            focusNode: focusNode, onSubmitted: onSubmitted ?? (_) => FocusScope.of(context).unfocus(),
            style: TextStyle(fontSize: 14, color: fg),
            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none,
              hint: ReaderSearchHint(label: hint ?? config['hint'], foreground: fg)),
          )),
          ValueListenableBuilder(valueListenable: controller, builder: (_, value, _) =>
            Row(mainAxisSize: MainAxisSize.min, children: [
            if (value.text.isNotEmpty) IconButton(
              onPressed: () {
                controller.clear();
                onChanged?.call('');
                FocusScope.of(context).unfocus();
              }, tooltip: config['labels']['clear'],
              constraints: const BoxConstraints.tightFor(width: 32), padding: EdgeInsets.zero,
              icon: Icon(Icons.close, color: fg, size: 18)),
            if (onSubmitted != null && config['labels']['search'] != null) IconButton(
              onPressed: () => onSubmitted!(value.text), tooltip: config['labels']['search'],
              constraints: const BoxConstraints.tightFor(width: 28), padding: EdgeInsets.zero,
              icon: Icon(Icons.chevron_right, color: fg, size: 24)),
          ])),
        ]));
  }
}

class ReaderSearchHint extends StatelessWidget {
  const ReaderSearchHint({super.key, required this.label, required this.foreground});
  final String label;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Row(children: [
    const SizedBox(width: 3),
    const ImageIcon(AssetImage('assets/navigation/search_hint.png'), size: 14, color: Color(0xffc0c0c0)),
    const SizedBox(width: 3),
    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 14, color: foreground.withValues(alpha: .55)))),
    const SizedBox(width: 4),
  ]);
}

class ReaderListBar extends StatelessWidget {
  const ReaderListBar({super.key, required this.config, required this.action, required this.onAction, this.trailing});
  final Widget? trailing;
  final Map config;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final primary = Color(config['primary']);
    final onPrimary = readerBrightness(primary) == Brightness.light
        ? Colors.black87 : Colors.white;
    return Material(color: primary, child: SizedBox(height: kToolbarHeight, child: Row(children: [
          const SizedBox(width: 16),
          Expanded(child: Text(config['labels']['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 20, color: onPrimary, fontWeight: FontWeight.w500))),
          TextButton(onPressed: onAction,
            child: Text(action.toUpperCase(), style: TextStyle(color: onPrimary))),
          ?trailing,
        ])));
  }
}

InputDecoration ruleInput(String label, Color accent) => InputDecoration(
  constraints: const BoxConstraints(minHeight: 57),
  labelText: label,
  labelStyle: TextStyle(color: accent, fontSize: 18),
  floatingLabelStyle: TextStyle(color: accent, fontSize: 16),
  contentPadding: const EdgeInsets.only(top: 1, bottom: 8),
  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)),
);

class ReaderDivider extends StatelessWidget {
  const ReaderDivider({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1 / MediaQuery.devicePixelRatioOf(context),
    width: double.infinity,
    child: ColoredBox(color: color ?? Theme.of(context).dividerColor),
  );
}

Widget middleEllipsis(String title, TextStyle style) => LayoutBuilder(builder: (context, bounds) {
  final painter = TextPainter(textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context), maxLines: 1);
  bool fits(String text) {
    painter.text = TextSpan(text: text, style: style);
    painter.layout();
    return painter.width <= bounds.maxWidth;
  }
  var display = title;
  if (!fits(title)) {
    final chars = title.characters.toList();
    int low = 0, high = chars.length;
    String shorten(int count) => '${chars.take((count + 1) ~/ 2).join()}…${chars.skip(chars.length - count ~/ 2).join()}';
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (fits(shorten(mid))) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    display = shorten(low);
  }
  painter.dispose();
  return Text(display, semanticsLabel: title, style: style, maxLines: 1, softWrap: false);
});

Future<int?> readerActionMenu(BuildContext anchor, Iterable<Map> items) {
  if (items.isEmpty) return Future.value();
  return showMenu<int>(
    context: anchor,
    positionBuilder: (_, _) {
      final box = anchor.findRenderObject() as RenderBox;
      final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox;
      final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
      return RelativeRect.fromRect(rect, Offset.zero & overlay.size);
    },
    items: [
      for (final item in items)
        if (item['checkable'] == true)
          CheckedPopupMenuItem<int>(value: item['id'], checked: item['checked'], child: Text(item['title']))
        else PopupMenuItem<int>(value: item['id'], child: Text(item['title'])),
    ],
  );
}

PopupMenuItem<T> readerMenuOption<T>(Color color, T value, String label, {String? asset, bool? checked, bool radio = false}) {
  return PopupMenuItem(value: value,
    textStyle: TextStyle(fontSize: 16, color: color),
    padding: EdgeInsets.symmetric(horizontal: asset == null ? 16 : 8),
    child: Semantics(checked: checked, inMutuallyExclusiveGroup: radio, child: Row(children: [
      if (asset != null) ...[
        ImageIcon(AssetImage('assets/navigation/$asset.png'), color: color),
        const SizedBox(width: 8),
      ],
      Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (checked != null)
        Icon(radio ? (checked ? Icons.radio_button_checked : Icons.radio_button_off)
            : (checked ? Icons.check_box : Icons.check_box_outline_blank), color: color, size: 22),
    ])),
  );
}
