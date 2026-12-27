import 'package:flutter/material.dart';

import 'manga_settings.dart';

class MangaFooterPanel extends StatefulWidget {
  const MangaFooterPanel({
    super.key,
    required this.saved,
    required this.changed,
    this.labels = const {
      'title': '漫画页脚',
      'chapters': '隐藏章节信息',
      'pages': '隐藏页码信息',
      'progress': '隐藏阅读进度',
      'name': '章节名',
      'chapterLabel': '章节标签',
      'chapter': '章节数',
      'pageLabel': '页码标签',
      'page': '页码',
      'ratioLabel': '进度标签',
      'ratio': '百分比',
      'footer': '页脚',
      'show': '显示',
      'hide': '隐藏',
      'left': '靠左',
      'center': '居中',
    },
  });
  final String saved;
  final ValueChanged<String> changed;
  final Map<String, String> labels;

  @override
  State<MangaFooterPanel> createState() => _MangaFooterState();
}

class _MangaFooterState extends State<MangaFooterPanel> {
  late final flags = mangaFlags(widget.saved);
  void _set(String key, bool? value) {
    if (value == null || flags[key] == value) return;
    setState(() => flags[key] = value);
    widget.changed(mangaFooterJson(flags));
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final labels = widget.labels;
    Widget option(String key, String label, [bool? radio]) {
      void tap() => _set(key, radio ?? !flags[key]!);
      return MergeSemantics(
        child: InkWell(
          onTap: tap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 32,
                child: radio == null
                    ? Checkbox(value: flags[key], activeColor: accent, onChanged: (v) => _set(key, v))
                    : Radio<bool>(value: radio, activeColor: accent),
              ),
              Flexible(child: Text(labels[label]!)),
            ],
          ),
        ),
      );
    }

    Widget heading(String key) => Padding(padding: const EdgeInsets.only(top: 16), child: Text(labels[key]!));
    Widget row(List<Widget> children) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, top: 8),
      child: Wrap(spacing: 10, children: children),
    );
    Widget pair(String key, String first, String second) => RadioGroup<bool>(
      groupValue: flags[key],
      onChanged: (v) => _set(key, v),
      child: row([option(key, first, false), option(key, second, true)]),
    );

    return Material(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(labels['title']!, style: TextStyle(color: accent, fontSize: 18)),
              for (final section in const {
                'chapters': ['chapterLabel', 'chapter', 'name'],
                'pages': ['pageLabel', 'page'],
                'progress': ['ratioLabel', 'ratio'],
              }.entries) ...[
                heading(section.key),
                row([for (final key in section.value) option(key, key)]),
              ],
              heading('footer'),
              pair('hidden', 'show', 'hide'),
              pair('center', 'left', 'center'),
            ],
          ),
        ),
      ),
    );
  }
}
