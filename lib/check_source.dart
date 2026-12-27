import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class CheckSourcePanel extends StatefulWidget {
  const CheckSourcePanel({super.key, required this.submit});
  final ValueChanged<Map?> submit;

  @override
  State<CheckSourcePanel> createState() => _CheckSourceState();
}

class _CheckSourceState extends State<CheckSourcePanel> {
  static const _keys = ['search', 'discover', 'info', 'chapters', 'content'];
  final _seconds = TextEditingController(text: '180');
  final _checked = {for (final key in _keys) key: key != 'discover'};

  @override
  void dispose() {
    _seconds.dispose();
    super.dispose();
  }

  void _toggle(String key) {
    setState(() {
      final value = !_checked[key]!;
      _checked[key] = value;
      if (!value) {
        if (key == 'search') _checked['discover'] = true;
        if (key == 'discover') _checked['search'] = true;
        if (key == 'info') _checked['chapters'] = false;
        if (key == 'info' || key == 'chapters') _checked['content'] = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = colors.primary;
    const labels = <String, dynamic>{
      'title': '校验',
      'timeout': '每个来源超时（秒）',
      'items': '校验项',
      'search': '搜索',
      'discover': '发现',
      'info': '详情',
      'chapters': '目录',
      'content': '正文',
      'cancel': '取消',
      'ok': '确定',
    };
    Widget option(String key) {
      final enabled = switch (key) {
        'chapters' => _checked['info']!,
        'content' => _checked['chapters']!,
        _ => true,
      };
      return MergeSemantics(
        child: InkWell(
          onTap: enabled ? () => _toggle(key) : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 32,
                child: Checkbox(
                  value: _checked[key],
                  activeColor: accent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                  onChanged: enabled ? (_) => _toggle(key) : null,
                ),
              ),
              Flexible(
                child: Text(
                  labels[key],
                  style: TextStyle(fontSize: 14, color: enabled ? colors.onSurface : colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: colors.surface,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: kToolbarHeight,
              child: AppBar(
                primary: false,
                automaticallyImplyLeading: false,
                elevation: 0,
                title: Text(labels['title']),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
              child: TextField(
                controller: _seconds,
                keyboardType: TextInputType.number,
                style: TextStyle(fontSize: 18, color: colors.onSurface),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: ruleInput(labels['timeout'], accent),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(labels['items'], style: TextStyle(color: accent, fontSize: 14)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(alignment: WrapAlignment.spaceBetween, children: _keys.map(option).toList()),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                children: [
                  for (final action in ['cancel', 'ok'])
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.all(12),
                        minimumSize: Size.zero,
                        foregroundColor: accent,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, height: 1.36),
                      ),
                      onPressed: () => action == 'cancel'
                          ? widget.submit(null)
                          : widget.submit({'seconds': _seconds.text, ..._checked}),
                      child: Text(labels[action]),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
