import 'package:flutter/material.dart';
import 'app_labels.dart';

class EffectiveRulesPanel extends StatelessWidget {
  const EffectiveRulesPanel({super.key, required this.rows, required this.open});
  final List<String> rows;
  final ValueChanged<int> open;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.label('effective_replaces', '起效的替换'))),
    body: rows.isEmpty
        ? const Center(child: Text('本章没有起效的替换'))
        : ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, index) => ListTile(
              title: Text(rows[index], maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => open(index),
            ),
          ),
  );
}
