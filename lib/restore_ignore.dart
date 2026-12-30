import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'reader_theme.dart';

const restorePreferences = {
  'readConfig': ('read_config', '阅读界面设置'),
  'themeMode': ('theme_mode', '主题模式'),
  'themeConfig': ('theme_config', '主题配置'),
  'coverConfig': ('cover_config', '封面设置'),
  'bookshelfLayout': ('bookshelf_layout', '书架布局'),
  'showRss': ('show_rss', '显示订阅'),
  'threadCount': ('thread_count', '线程数'),
  'localBook': ('local_book', '本地书籍'),
};

Map<String, bool> restoreFlags(Object? flags) => {
  if (flags is Map)
    for (final key in restorePreferences.keys)
      if (flags[key] case final bool value) key: value,
};

Future<void> restoreIgnoreDialog(BuildContext context, Map colors, List<bool> initial,
    Future<void> Function(int index, bool value) save) {
  final title = context.label('restore_ignore', '恢复忽略列表');
  final items = [for (final (key, fallback) in restorePreferences.values) context.label(key, fallback)];
  return readerDialog<void>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 560, height: 64 + 48.0 * items.length,
        child: RestoreIgnorePanel(title: title, items: items, initial: initial, save: save, colors: colors),
      ),
    ),
  );
}

class RestoreIgnorePanel extends StatefulWidget {
  const RestoreIgnorePanel({super.key, this.title = '恢复忽略', this.colors = const {},
      required this.items, required this.initial, required this.save});
  final String title;
  final Map colors;
  final List<String> items;
  final List<bool> initial;
  final Future<void> Function(int index, bool value) save;

  @override
  State<RestoreIgnorePanel> createState() => _RestoreIgnoreState();
}

class _RestoreIgnoreState extends State<RestoreIgnorePanel> {
  late final checked = List<bool>.of(widget.initial);
  final _saving = <int>{};
  Future<void> _pending = Future.value();
  String? _error;

  Future<void> _save(int index, bool value) async {
    try {
      await widget.save(index, value);
      if (mounted) {
        setState(() {
          checked[index] = value;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      _saving.remove(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = widget.colors;
    final text = colors['text'] == null ? theme.colorScheme.onSurface : Color(colors['text']);
    final dialog = colors.isNotEmpty;
    return Material(
      color: Color(colors['dialog'] ?? colors['background'] ?? theme.colorScheme.surface.toARGB32()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: dialog ? const EdgeInsets.fromLTRB(24, 18, 24, 8) : const EdgeInsets.fromLTRB(24, 20, 24, 10),
            child: Text(
              widget.title,
              style: TextStyle(color: text, fontSize: 20, height: dialog ? 1.5 : 1.2, letterSpacing: 0,
                  fontWeight: FontWeight.w500),
            ),
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  _error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: text),
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: widget.items.length,
              itemBuilder: (_, index) => CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                checkboxShape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
                activeColor: colors['accent'] == null ? null : Color(colors['accent']),
                value: checked[index],
                title: Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(widget.items[index], style: TextStyle(color: text, fontSize: 18, letterSpacing: 0)),
                ),
                onChanged: (value) {
                  if (_saving.add(index)) _pending = _pending.then((_) => _save(index, value!));
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
