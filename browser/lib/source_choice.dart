import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'web_icon.dart';

/// The source type and RSS article style are stored as zero-based option indices.
class SourceChoice extends StatefulWidget {
  const SourceChoice({super.key, required this.menu, required this.items, required this.initial, required this.onChanged,
    required this.decoration, required this.color, required this.night, required this.menuColor,
    required this.menuBorder, required this.highlight});
  final MenuController menu;
  final bool night;
  final List<String> items;
  final num? initial;
  final ValueChanged<int> onChanged;
  final InputDecoration decoration;
  final Color color, menuColor, menuBorder, highlight;

  @override
  State<SourceChoice> createState() => _SourceChoiceState();
}

class _SourceChoiceState extends State<SourceChoice> {
  MenuController get menu => widget.menu;
  final focus = FocusNode();
  final scroll = ScrollController(keepScrollOffset: false);
  late num? value = widget.initial;
  int hover = -1;
  bool pointing = false;
  static const rowHeight = 34.0;
  Color get accent => widget.decoration.focusedBorder!.borderSide.color;
  Color get placeholder => widget.decoration.hintStyle!.color!;

  Color get border {
    if (focus.hasFocus) return accent;
    if (pointing) return Color(widget.night ? 0xff6c6e72 : 0xffc0c4cc);
    return widget.decoration.enabledBorder!.borderSide.color;
  }

  int get selected {
    final index = value;
    return index != null && index >= 0 && index < widget.items.length && index == index.truncate()
        ? index.toInt() : -1;
  }

  @override
  void dispose() {
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toggle() {
    if (menu.isOpen) {
      menu.close();
      return;
    }
    menu.open();
  }

  void choose(int index) {
    setState(() => value = index);
    menu.close();
    widget.onChanged(index);
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || hover < 0) return;
      final top = hover * rowHeight;
      final bottom = top + rowHeight - scroll.position.viewportDimension;
      if (top < scroll.offset) {
        scroll.jumpTo(top);
      } else if (bottom > scroll.offset) {
        scroll.jumpTo(bottom);
      }
    });
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      if (!menu.isOpen) {
        toggle();
      } else {
        // An empty field opens without a highlight. Down starts at the first
        // option and Up starts at the last. Moving past either end wraps.
        final next = key == LogicalKeyboardKey.arrowDown ? hover + 1 : math.max(0, hover) - 1;
        setState(() => hover = next % widget.items.length);
        reveal();
      }
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (!menu.isOpen) {
        toggle();
      } else if (hover >= 0) {
        choose(hover);
      }
    } else if (key == LogicalKeyboardKey.escape && menu.isOpen) {
      menu.close();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget option(int index) {
    final active = index == selected;
    return Semantics(role: SemanticsRole.menuItemRadio, checked: active, container: true,
      child: MouseRegion(cursor: SystemMouseCursors.click, onEnter: (_) => setState(() => hover = index),
        child: GestureDetector(onTap: () => choose(index), child: Container(
          height: rowHeight, color: index == hover ? widget.highlight : Colors.transparent,
          alignment: Alignment.centerLeft, padding: const EdgeInsets.only(left: 20, right: 32),
          child: Text(widget.items[index], overflow: TextOverflow.ellipsis,
            style: TextStyle(color: active ? accent : widget.color, fontSize: 14,
              fontWeight: active ? FontWeight.bold : FontWeight.normal))))));
  }

  Widget overlay(BuildContext context, RawMenuOverlayInfo info) {
    final anchor = info.anchorRect;
    final below = info.overlaySize.height - anchor.bottom - 12;
    final width = anchor.width + 2;
    final desired = widget.items.length * rowHeight + 14;
    // Prefer the original placement below the field, then its right edge on
    // short desktop windows. Keep every row reachable in smaller viewports.
    final side = below < desired + 5 && anchor.right + 12 + width <= info.overlaySize.width;
    final up = !side && below < desired && anchor.top - 12 >= desired;
    final available = side ? info.overlaySize.height - 4 : up ? anchor.top - 12 : below;
    final height = math.min(desired, math.max(0.0, available));
    final top = side
        ? (anchor.center.dy - height / 2).clamp(2.0, math.max(2.0, info.overlaySize.height - height - 2)).toDouble()
        : up ? anchor.top - height - 12 : anchor.bottom + 12;
    return Stack(children: [
      Positioned(left: side ? anchor.right + 12 : anchor.left, width: width, top: top, height: height,
        child: TapRegion(groupId: info.tapRegionGroupId, child: Stack(clipBehavior: Clip.none, children: [
          DecoratedBox(decoration: BoxDecoration(color: widget.menuColor, border: Border.all(color: widget.menuBorder),
            borderRadius: BorderRadius.circular(4), boxShadow: [
              BoxShadow(color: Color(widget.night ? 0xb8000000 : 0x1f000000), blurRadius: 9.53),
            ]),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 7),
              child: Semantics(role: SemanticsRole.menu, container: true, explicitChildNodes: true,
                child: ListView(controller: scroll, padding: EdgeInsets.zero, itemExtent: rowHeight,
                  children: List.generate(widget.items.length, option))))),
          Positioned(left: side ? -4 : anchor.width / 2 - 5, bottom: up ? -4 : null,
            top: side ? anchor.center.dy - top - 5 : up ? null : -4,
            child: Transform.rotate(angle: (side ? -1 : up ? 5 : 1) * math.pi / 4, child: Container(
              width: 10, height: 10, decoration: BoxDecoration(color: widget.menuColor,
                border: Border(top: BorderSide(color: widget.menuBorder), left: BorderSide(color: widget.menuBorder)))))),
        ]))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final label = selected < 0 ? value?.toString() ?? 'Select' : widget.items[selected];
    return RawMenuAnchor(controller: menu, childFocusNode: focus, overlayBuilder: overlay, onOpen: () {
      hover = selected;
      reveal();
    },
      builder: (context, menu, _) => Semantics(role: SemanticsRole.comboBox, expanded: menu.isOpen,
        child: Focus(focusNode: focus, onKeyEvent: key, onFocusChange: (active) {
          if (!active && menu.isOpen) menu.close();
          if (mounted) setState(() {});
        }, child: MouseRegion(cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => pointing = true), onExit: (_) => setState(() => pointing = false),
          child: GestureDetector(onTap: toggle, child: Container(height: 32, padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(border: Border.all(color: border),
              borderRadius: BorderRadius.circular(4)),
            child: Row(children: [
              Expanded(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(
                fontSize: 14, color: menu.isOpen || value == null ? placeholder : widget.color))),
              AnimatedRotation(turns: menu.isOpen ? .5 : 0, duration: const Duration(milliseconds: 300),
                child: Icon(WebIcons.arrowDown, size: 14, color: placeholder)),
            ])))))));
  }
}
