import 'dart:math' as math;

import 'package:flutter/material.dart';

Widget sourceButtons(BuildContext context, double width, List kinds, Color text,
  void Function(Map item) onTap, {Color? loginColor, Color? pressed}) {
  final login = loginColor != null;
  final night = Theme.of(context).brightness == Brightness.dark;
  final background = loginColor ?? Color(night ? 0x634d4d4d : 0x63acacac);
  final highlight = pressed ?? Color(night ? 0x63686868 : 0x63858585);
  final style = TextStyle(inherit: false, fontSize: 14, color: text, letterSpacing: 0,
    height: login ? 19 / 14 : 22 / 14);
  final radius = BorderRadius.circular(16);
  final rows = <Widget>[];
  final line = <({Map kind, double width, double grow})>[];
  var used = 0.0;
  var totalGrow = 0.0;
  void finishLine() {
    if (line.isEmpty) return;
    final extra = totalGrow > 0 ? math.max(0.0, width - used) / totalGrow : 0.0;
    if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
    rows.add(Row(spacing: 8, children: [
      for (final item in line)
        SizedBox(
          width: item.width + item.grow * extra,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Material(
              color: background, borderRadius: radius,
              child: InkWell(
                borderRadius: radius, highlightColor: highlight,
                onTap: login || (item.kind['url'] as String?)?.trim().isNotEmpty == true
                    ? () => onTap(item.kind) : null,
                child: Padding(
                  padding: login ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
                  child: Text(item.kind['title'], style: style, maxLines: 1,
                    textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
        ),
    ]));
    line.clear();
    used = totalGrow = 0;
  }

  final painter = TextPainter(
    textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  );
  for (final kind in kinds) {
    final basis = (kind['basis'] as num?)?.toDouble() ?? -1.0;
    final grow = math.max(0.0, (kind['grow'] as num?)?.toDouble() ?? 0.0);
    painter.text = TextSpan(text: kind['title'], style: style);
    painter.layout();
    final extent = basis >= 0 ? width * basis + 6 : painter.width.ceilToDouble() + (login ? 38 : 30);
    if (kind['wrap'] == true || used + 8 + extent > width) finishLine();
    final size = math.min(width, extent);
    used += (line.isEmpty ? 0 : 8) + size;
    totalGrow += grow;
    line.add((kind: kind, width: size, grow: grow));
  }
  painter.dispose();
  finishLine();
  return Column(children: rows);
}
