import 'package:flutter/material.dart';

import 'app_labels.dart';

class TapGridScreen extends StatefulWidget {
  const TapGridScreen({super.key, required this.cells, required this.actions, required this.save});
  final List<int> cells;
  final List<String> actions;
  final ValueChanged<List<int>> save;

  @override
  State<TapGridScreen> createState() => _TapGridScreenState();
}

class _TapGridScreenState extends State<TapGridScreen> {
  late final _cells = List<int>.of(widget.cells);
  List<String> get _actions => widget.actions;
  Future<void> _select(int index) async {
    final choice = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('选择动作'),
        children: [
          for (final (i, item) in _actions.indexed)
            if (item.isNotEmpty) SimpleDialogOption(onPressed: () => Navigator.pop(dialog, i - 1), child: Text(item)),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final next = [..._cells]..[index] = choice;
    if (!next.contains(0)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('至少保留一个菜单区域')));
      return;
    }
    setState(() => _cells[index] = choice);
    widget.save(next);
  }

  String _title(int action) => action >= -1 && action < _actions.length - 1 ? _actions[action + 1] : '';

  @override
  Widget build(BuildContext context) {
    final labels = {'title': context.label('click_regional_config', '点击区域设置'), 'close': context.label('close', '关闭')};
    Widget card(Widget child) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: const Color(0xb3343434),
        textStyle: const TextStyle(color: Colors.white, fontSize: 14),
        borderRadius: BorderRadius.circular(3),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
    // LinearLayout gives each weighted child an integer share of the remaining pixels.
    final density = MediaQuery.devicePixelRatioOf(context);
    List<double> thirds(double extent) {
      final pixels = (extent * density).round();
      final first = pixels ~/ 3;
      final second = (pixels - first) ~/ 2;
      return [first / density, second / density, extent - (first + second) / density];
    }

    Widget cell(int index) => card(
      InkWell(
        onTap: () => _select(index),
        child: Center(child: Text(_title(_cells[index]), textAlign: TextAlign.center)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Column(
        children: [
          card(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text(labels['title']!)),
                  InkWell(
                    onTap: () => Navigator.maybePop(context),
                    child: Icon(Icons.close, color: Colors.white, semanticLabel: labels['close']),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final widths = thirds(constraints.maxWidth);
                final heights = thirds(constraints.maxHeight);
                return Column(
                  children: [
                    for (var row = 0; row < 3; row++)
                      SizedBox(
                        height: heights[row],
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var col = 0; col < 3; col++)
                              SizedBox(width: widths[col], child: cell(row * 3 + col)),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
