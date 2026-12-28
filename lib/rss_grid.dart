import 'package:flutter/material.dart';

class RssGrid extends StatelessWidget {
  const RssGrid({super.key, required this.items, required this.rulesLabel, required this.secondary,
    required this.rules, required this.open, required this.menu, required this.icon});

  final List items;
  final String rulesLabel;
  final Color secondary;
  final VoidCallback rules;
  final ValueChanged<Map> open;
  final void Function(BuildContext, Map) menu;
  final Widget Function(Map) icon;

  @override
  Widget build(BuildContext context) => GridView.builder(
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4, mainAxisExtent: 98 + MediaQuery.textScalerOf(context).scale(36),
          ),
          itemCount: items.length + 1,
          itemBuilder: (_, index) => Builder(builder: (tile) {
            final item = index == 0 ? null : items[index - 1];
            final String name = item?['name'] ?? rulesLabel;
            // Give long Latin words a midpoint break when a narrow grid cell cannot fit them.
            final title = name.replaceAllMapped(RegExp(r'[A-Za-z]{7,}'), (match) {
              final word = match[0]!;
              final split = (word.length + 1) ~/ 2;
              return '${word.substring(0, split)}\u200b${word.substring(split)}';
            });
            return InkWell(
              onTap: () => item == null ? rules() : open(item),
              onLongPress: item == null ? null : () => menu(tile, item),
              child: Column(children: [
                const SizedBox(height: 16),
                ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox.square(
                  dimension: 50,
                  child: item == null
                      ? Image.asset('assets/image_funread.png', fit: BoxFit.cover, excludeFromSemantics: true)
                      : icon(item),
                )),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(title, semanticsLabel: name, textAlign: TextAlign.center,
                    style: TextStyle(color: secondary, fontSize: 13, height: 1.4, letterSpacing: 0),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ]),
            );
          }),
        );
}
