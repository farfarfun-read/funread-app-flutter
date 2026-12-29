import 'package:flutter/material.dart';

import 'api.dart';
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
  static const _translucent = Color(0x99343434);

  Future<void> _select(int index) async {
    final choice = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(context.label('select_action', '选择操作')),
        children: [
          for (final action in androidTapActions.values)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, action), child: Text(_title(action))),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    setState(() => _cells[index] = choice);
    // Keep the saved layout usable while moving the menu between cells.
    if (_cells.contains(0)) widget.save([..._cells]);
  }

  void _onPop(bool didPop) {
    if (!didPop || _cells.contains(0)) return;
    widget.save([..._cells]..[4] = 0);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('当前没有配置菜单区域,自动恢复中间区域为菜单.')),
    );
  }

  String _title(int action) => switch (action) {
    13 => context.label('read_aloud_pause_resume', '朗读暂停/继续'),
    18 => context.label('replace_state_change', '替换(启用/禁用)'),
    19 => context.label('search_content', '全文搜索'),
    _ => widget.actions[action + 1],
  };

  @override
  Widget build(BuildContext context) {
    final labels = {'title': context.label('click_regional_config', '点击区域设置'), 'close': context.label('close', '关闭')};
    Widget card(Widget child) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: _translucent,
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
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) => _onPop(didPop),
      child: Container(
        color: _translucent,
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
      ),
    );
  }
}
