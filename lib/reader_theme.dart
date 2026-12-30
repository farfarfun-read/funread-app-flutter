import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/services.dart';

import 'api.dart';

Brightness readerBrightness(Color color) => colorLight(color.toARGB32()) ? Brightness.light : Brightness.dark;

Color shiftReaderColor(Color color, double factor) {
  final hsv = HSVColor.fromColor(color);
  return hsv.withValue((hsv.value * factor).clamp(0.0, 1.0)).toColor();
}

SwitchThemeData readerSwitchTheme(Color accent, bool night) {
  final active = night ? shiftReaderColor(accent, 1.1) : accent;
  WidgetStateProperty<Color> colors(bool thumb) => WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.disabled)) {
      if (thumb) return Color(night ? 0xff424242 : 0xffbdbdbd);
      return Color(night ? 0x1affffff : 0x1f000000);
    }
    if (states.contains(WidgetState.selected)) {
      return thumb ? active : active.withAlpha((active.a * 127.5).round());
    }
    if (thumb) return Color(night ? 0xffbdbdbd : 0xfffafafa);
    return Color(night ? 0x4dffffff : 0x43000000);
  });
  return SwitchThemeData(thumbColor: colors(true), trackColor: colors(false));
}

/// SwitchCompat's 22 dp track is shorter than Flutter's 33 dp Material track.
/// Leave thumb motion, dragging, focus and semantics to the actual Switch.
class ReaderSwitch extends StatelessWidget {
  const ReaderSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = SwitchTheme.of(context);
    final track = theme.trackColor?.resolve({
      if (value) WidgetState.selected,
      if (onChanged == null) WidgetState.disabled,
    });
    return SizedBox(width: 46, height: 43, child: Stack(alignment: Alignment.center, children: [
      if (track != null) AnimatedContainer(
        duration: kThemeAnimationDuration, width: 22, height: 14,
        decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(7)),
      ),
      Positioned.fill(child: Switch(
        value: value, onChanged: onChanged,
        thumbColor: theme.thumbColor,
        trackColor: track == null ? null : const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: track == null ? null : const WidgetStatePropertyAll(0),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      )),
    ]));
  }
}

// Android dims the screen once, even when a second dialog opens above the first.
// Keep the route's hit barrier and the dialog state, and paint only the top scrim.
Future<T?> readerDialog<T>({
  required BuildContext context, required WidgetBuilder builder,
  Color barrierColor = const Color(0x99000000), AnimationStyle? animationStyle,
}) => showDialog<T>(
  context: context, barrierColor: Colors.transparent, useSafeArea: false, animationStyle: animationStyle,
  builder: (context) {
    final content = SafeArea(child: Builder(builder: builder));
    if (barrierColor.a == 0) return content;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Stack(fit: StackFit.expand, children: [
        IgnorePointer(child: ColoredBox(color: ModalRoute.isCurrentOf(context) == true ? barrierColor : Colors.transparent)),
        content,
      ]),
    );
  },
);

class ReaderTheme extends StatelessWidget {
  const ReaderTheme({super.key, required this.config, required this.child, this.brightness = readerBrightness,
      this.buttonTextStyle});

  final Map config;
  final Widget child;
  final Brightness Function(Color) brightness;
  final TextStyle? buttonTextStyle;

  @override
  Widget build(BuildContext context) {
    final background = Color(config['background']);
    final primary = Color(config['primary']);
    final navigation = Color(config['navigation'] ?? config['background']);
    final accent = Color(config['accent'] ?? config['primary']);
    final surface = brightness(background);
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
          brightness: surface,
          primaryColor: primary,
          dividerColor: Color(config['divider'] ?? 0x8fe0e0e0),
          useMaterial3: false,
          textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
            foregroundColor: accent, textStyle: buttonTextStyle,
          )),
          popupMenuTheme: PopupMenuThemeData(
            color: background, position: PopupMenuPosition.under,
            shape: const RoundedRectangleBorder(),
            textStyle: TextStyle(fontSize: 14, color: Color(config['text'] ?? (dark ? 0xffffffff : 0xff212121))),
          ),
          switchTheme: readerSwitchTheme(accent, config['night'] is bool ? config['night'] : surface == Brightness.dark),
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

Widget readerAlert(Map colors, String title, Widget content, List<Widget> actions, {
  bool opening = false, bool fullWidth = false,
  EdgeInsetsGeometry? contentPadding,
}) =>
    ReaderTheme(
      config: colors,
      buttonTextStyle: opening ? const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0) : null,
      child: AlertDialog(
        scrollable: true,
        backgroundColor: Color(colors['background']),
        insetPadding: EdgeInsets.symmetric(horizontal: opening || fullWidth ? 0 : 8, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titlePadding: EdgeInsets.fromLTRB(24, opening ? 19 : 18, 24, 0),
        title: Text(title),
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: Color(colors['text'])),
        contentTextStyle: TextStyle(fontSize: 16, height: 1.5, color: Color(colors['text'])),
        contentPadding: contentPadding ?? EdgeInsets.fromLTRB(
          24, opening || fullWidth ? 8 : 10, 24, opening ? 24 : fullWidth ? 4 : 2,
        ),
        content: SizedBox(width: 480, child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: opening ? 0 : 48), child: content)),
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 12, 4),
        buttonPadding: EdgeInsets.zero,
        actions: actions,
      ),
    );

// XML textSize resolves to whole physical pixels after Android's nonlinear sp scaling.
double readerTextSize(BuildContext context, double sp) {
  final density = MediaQuery.devicePixelRatioOf(context);
  return (MediaQuery.textScalerOf(context).scale(sp) * density).round() / density;
}

// Android centers child views with integer pixel offsets. Snap only the painted
// artwork, keeping the full row and navigation hit areas unchanged.
Widget readerPixelAlign(Widget child) => _PixelAlign(child: child);

class _PixelAlign extends SingleChildRenderObjectWidget {
  const _PixelAlign({required super.child});

  @override
  _AlignedPaint createRenderObject(BuildContext context) => _AlignedPaint(MediaQuery.devicePixelRatioOf(context));

  @override
  void updateRenderObject(BuildContext context, _AlignedPaint renderObject) {
    renderObject
      ..density = MediaQuery.devicePixelRatioOf(context)
      ..markNeedsPaint();
  }
}

class _AlignedPaint extends RenderProxyBox {
  _AlignedPaint(this.density);
  double density;

  // Shaped glyph advances can land just below an integer pixel.
  double _snap(double value) => (value * density + .001).floor() / density;

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, Offset(_snap(offset.dx), _snap(offset.dy)));
}

// TextView rounds the Noto Sans CJK ascent and descent separately.
double? _preferenceHeight(double size) =>
    size == 0 ? null : ((1.16 * size).ceil() + (.288 * size).ceil()) / size;

Color _preferenceText(Map colors) => switch (colors['background']) {
  0xfff6f7fb => const Color(0xde000000),
  0xff161b29 => Colors.white,
  _ => Color(colors['text']),
};

Widget preferenceValue(Map colors, String title) => Builder(builder: (context) {
  final size = readerTextSize(context, 14);
  final night = Theme.of(context).brightness == Brightness.dark;
  return readerPixelAlign(Container(
    decoration: BoxDecoration(color: Color(night ? 0x634d4d4d : 0x63acacac),
        borderRadius: BorderRadius.circular(16)),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    child: Text(title, textScaler: TextScaler.noScaling, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: size, height: 1.4, letterSpacing: 0, color: _preferenceText(colors))),
  ));
});

Widget preferenceSwitch(Map colors, String title, String summary, bool value, ValueChanged<bool>? change,
    {Widget? leading, VoidCallback? hold}) =>
    preferenceRow(colors, title, summary, change == null ? null : () => change(!value), leading: leading, hold: hold,
        trailing: ReaderSwitch(value: value, onChanged: change));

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
        readerPixelAlign(SizedBox.square(dimension: 24,
          child: Padding(padding: const EdgeInsets.only(top: 1), child: leading))),
        const SizedBox(width: 16),
      ],
      Expanded(child: Builder(builder: (context) {
        final titleSize = readerTextSize(context, 16);
        final summarySize = readerTextSize(context, 13);
        final label = Text(title, textScaler: TextScaler.noScaling, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: titleSize, height: _preferenceHeight(titleSize),
                letterSpacing: 0, color: titleColor ?? _preferenceText(colors)));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (summary.isEmpty && trailing is ReaderSwitch)
            Transform.translate(offset: const Offset(0, -1), child: label)
          else
            label,
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(summary, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: summarySize, letterSpacing: 0,
                height: summary.codeUnits.every((unit) => unit < 128) ? 1.38
                    : _preferenceHeight(summarySize),
                color: switch (colors['background']) {
                  0xfff6f7fb => const Color(0xff616670),
                  0xff161b29 => const Color(0xffb3b3b3),
                  _ => Color(colors['secondary']),
                })),
          ],
        ]);
      })),
      if (trailing != null) ...[
        const SizedBox(width: 8),
        trailing,
      ],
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
            style: TextStyle(fontSize: 14, color: fg, letterSpacing: 0),
            cursorColor: fg,
            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none,
              hint: ReaderSearchHint(label: hint ?? config['hint'], foreground: fg)),
          )),
          ValueListenableBuilder(valueListenable: controller, builder: (_, value, _) =>
            Row(mainAxisSize: MainAxisSize.min, children: [
            if (value.text.isNotEmpty) IconButton(
              onPressed: () {
                controller.clear();
                onChanged?.call('');
                focusNode?.requestFocus();
              }, tooltip: config['labels']['clear'],
              constraints: const BoxConstraints.tightFor(width: 32), padding: EdgeInsets.zero,
              icon: Icon(Icons.close, color: fg, size: 24)),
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
    Padding(padding: const EdgeInsets.only(top: 2), child: CustomPaint(
      size: Size.square(MediaQuery.textScalerOf(context).scale(14)), painter: const _SearchHintPainter())),
    const SizedBox(width: 3),
    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 14, color: foreground.withValues(alpha: .55)))),
    const SizedBox(width: 4),
  ]);
}

// Draw ic_search_hint at the text size. Filtering the 14 px bitmap at a fractional
// position can stretch the nontransparent edge pixels into a visible square.
class _SearchHintPainter extends CustomPainter {
  const _SearchHintPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffc0c0c0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 46.55
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.scale(size.shortestSide / 1024);
    canvas.drawCircle(const Offset(462.43, 455.05), 416.025, paint);
    canvas.drawLine(const Offset(766.4, 757.5), const Offset(977.64, 968.71), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SearchHintPainter oldDelegate) => false;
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

// Android aligns the menu with the toolbar edge. Flutter's showMenu always adds an 8dp gutter.
Future<T?> readerToolbarMenu<T>({
  required BuildContext context,
  required Offset anchor,
  required List<PopupMenuEntry<T>> items,
  double? rowHeight,
  bool requestFocus = true,
  Color? color,
}) {
  if (items.isEmpty) return Future.value();
  final height = items.fold<double>(0, (sum, item) => sum + item.height);
  return showDialog<T>(
    context: context, useSafeArea: false, requestFocus: requestFocus, barrierColor: Colors.transparent,
    builder: (dialog) {
      final media = MediaQuery.of(dialog);
      final theme = Theme.of(dialog);
      final menu = theme.popupMenuTheme;
      final text = (menu.textStyle ?? theme.textTheme.titleMedium!).copyWith(fontSize: 16, letterSpacing: 0);
      final inset = media.padding + media.viewInsets;
      return Padding(padding: inset, child: LayoutBuilder(builder: (_, bounds) {
        final center = (anchor.dy - inset.top).clamp(0.0, bounds.maxHeight / 2);
        final below = anchor.dy - inset.top;
        final top = rowHeight == null
            ? (bounds.maxHeight - height).clamp(center, center + kMinInteractiveDimension / 2)
            : below + height <= bounds.maxHeight ? below : (below - rowHeight - height).clamp(0.0, bounds.maxHeight);
        final right = (bounds.maxWidth - anchor.dx + inset.left - (rowHeight == null ? 0 : 196))
            .clamp(0.0, rowHeight == null ? bounds.maxWidth / 2 : bounds.maxWidth);
        return Align(alignment: Alignment.topRight, child: Padding(
          padding: EdgeInsets.only(top: top, right: right),
          child: Semantics(
            role: SemanticsRole.menu,
            scopesRoute: true, namesRoute: true, explicitChildNodes: true,
            label: MaterialLocalizations.of(dialog).popupMenuLabel,
            child: DecoratedBox(
              decoration: const BoxDecoration(boxShadow: [
                BoxShadow(color: Color(0x0e000000), blurRadius: 4, offset: Offset(0, 4)),
                BoxShadow(color: Color(0x27000000), blurRadius: 20, offset: Offset(0, 16)),
              ]),
              child: Material(color: color ?? menu.color ?? theme.colorScheme.surface,
                child: PopupMenuTheme(data: menu.copyWith(textStyle: text), child: SizedBox(
                  width: 196, child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: items),
                  ),
                ))),
            ),
          ),
        ));
      }));
    },
  );
}

// Android shows a hollow grip when brightness or narration speed follows the system.
class ReaderSliderThumb extends RoundSliderThumbShape {
  final Color? background;
  const ReaderSliderThumb({this.background}) : super(enabledThumbRadius: 6, disabledThumbRadius: 4, elevation: 0);

  @override
  void paint(PaintingContext context, Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    if (enableAnimation.value == 0) {
      if (background case final color?) {
        context.canvas.drawCircle(center, enabledThumbRadius, Paint()..color = color);
      }
      context.canvas.drawCircle(center, 3, Paint()
        ..color = sliderTheme.disabledThumbColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
      return;
    }
    super.paint(context, center,
        activationAnimation: activationAnimation, enableAnimation: enableAnimation, isDiscrete: isDiscrete,
        labelPainter: labelPainter, parentBox: parentBox, sliderTheme: sliderTheme, textDirection: textDirection,
        value: value, textScaleFactor: textScaleFactor, sizeWithOverflow: sizeWithOverflow);
  }
}

Widget readerSeekBar(Slider slider, {double height = 25, Color? disabledThumbBackground}) => SizedBox(height: height, child: SliderTheme(
  data: SliderThemeData(
    trackHeight: 2,
    disabledThumbColor: slider.activeColor,
    disabledActiveTrackColor: disabledThumbBackground == null ? null : slider.inactiveColor,
    disabledInactiveTrackColor: slider.inactiveColor,
    trackShape: const RectangularSliderTrackShape(),
    thumbShape: disabledThumbBackground != null ? ReaderSliderThumb(background: disabledThumbBackground)
        : const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    tickMarkShape: SliderTickMarkShape.noTickMark,
  ),
  child: slider,
));

Widget readerMenuButton<T>({
  required String tooltip,
  required PopupMenuItemBuilder<T> itemBuilder,
  required ValueChanged<T> onSelected,
  Widget? icon, Color? color, bool enabled = true, bool alignToButton = false,
}) => Builder(builder: (button) => IconButton(
  tooltip: tooltip, icon: icon ?? const Icon(Icons.more_vert),
  onPressed: !enabled ? null : () async {
    final box = button.findRenderObject() as RenderBox;
    final end = box.localToGlobal(Offset(box.size.width, box.size.height / 2));
    final choice = await readerToolbarMenu<T>(
      context: button, items: itemBuilder(button), color: color,
      anchor: alignToButton ? end : Offset(MediaQuery.sizeOf(button).width, end.dy),
    );
    if (choice != null && button.mounted) onSelected(choice);
  },
));

// At 16sp Android's single-line labels occupy 22dp in Roboto and 24dp
// when a CJK fallback font contributes to the line metrics.
TextStyle readerOptionTextStyle(String label, Color color) => TextStyle(
  fontSize: 16, letterSpacing: 0, color: color,
  height: label.codeUnits.every((unit) => unit < 128) ? 22 / 16 : 1.5,
);

PopupMenuItem<T> readerMenuOption<T>(Color color, T value, String label, {
  String? asset, bool? checked, bool radio = false, Color? checkColor,
}) {
  return PopupMenuItem(value: value,
    textStyle: readerOptionTextStyle(label, color),
    padding: EdgeInsets.only(left: asset == null ? 16 : 8, right: checked == null ? 16 : 20),
    child: Semantics(checked: checked, inMutuallyExclusiveGroup: radio, child: Row(children: [
      if (asset != null) ...[
        // The Android import drawable is 28 × 24 dp. ImageIcon defaults to a square.
        if (asset == 'import')
          SizedBox(width: 28, height: 24, child: ImageIcon(const AssetImage('assets/navigation/import.png'), color: color))
        else
          ImageIcon(AssetImage('assets/navigation/$asset.png'), color: color),
        const SizedBox(width: 8),
      ],
      Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (checked != null)
        Icon(radio ? (checked ? Icons.radio_button_checked : Icons.radio_button_off)
            : (checked ? Icons.check_box : Icons.check_box_outline_blank), size: 24,
          color: checkColor ?? (checked ? color : readerBrightness(color) == Brightness.light ? Colors.white70 : Colors.black54)),
    ])),
  );
}
