import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'manga_settings.dart';

class MangaFooterPanel extends StatefulWidget {
  const MangaFooterPanel({
    super.key,
    required this.saved,
    required this.changed,
    this.labels,
    this.colors,
  });
  final String saved;
  final ValueChanged<String> changed;
  final Map<String, String>? labels;
  final Map? colors;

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
    final scheme = Theme.of(context).colorScheme;
    final colors = widget.colors;
    final accent = colors == null ? scheme.primary : Color(colors['accent']);
    final labels = widget.labels ?? {
      'title': context.label('manga_footer_config', '页脚配置'),
      'chapters': context.label('manga_header_chapter', '《章节和文案》隐藏'),
      'pages': context.label('manga_header_page', '《页数和文案》隐藏'),
      'progress': context.label('manga_header_progress', '《总进度和文案》隐藏'),
      'name': context.label('manga_check_chapter_name', '章节名称'),
      'chapterLabel': context.label('manga_check_chapter_label', '《章节.》文案'),
      'chapter': context.label('manga_check_chapter', '章节'),
      'pageLabel': context.label('manga_check_page_label', '《页数.》文案'),
      'page': context.label('manga_check_page_number', '页数'),
      'ratioLabel': context.label('manga_check_progress_label', '《总进度.》文案'),
      'ratio': context.label('manga_check_progress', '总进度'),
      'footer': context.label('manga_header_footer', '页脚'),
      'show': context.label('show', '显示'),
      'hide': context.label('hide', '隐藏'),
      'left': context.label('manga_radio_left', '靠左'),
      'center': context.label('manga_radio_center', '居中'),
    };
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
      color: colors == null ? scheme.surface : Color(colors['background']),
      textStyle: TextStyle(color: colors == null ? scheme.onSurface : Color(colors['text']),
          fontSize: 14, height: 22 / 14, letterSpacing: 0),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(labels['title']!, style: TextStyle(color: accent, fontSize: 18, height: 1.5)),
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

class MangaFooter extends StatelessWidget {
  const MangaFooter(this.clock, this.center, this.label, {super.key});

  final String clock, label;
  final bool center;

  Widget _text(String value) {
    const style = TextStyle(inherit: false, fontSize: 8, height: 10 / 8);
    return Stack(children: [
      ExcludeSemantics(child: Text(value, maxLines: 1, style: style.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xc8ffffff),
        shadows: const [Shadow(color: Color(0xff808080), blurRadius: 2, offset: Offset(1, 1))],
      ))),
      Text(value, maxLines: 1, style: style.copyWith(color: const Color(0xc8000000))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    return IgnorePointer(child: Padding(
      padding: EdgeInsets.fromLTRB(20.0 + (insets.left >= 10 ? insets.left : 0.0), 10,
        20.0 + (insets.right >= 10 ? insets.right : 0.0), 10),
      child: Row(children: [
        if (center) ExcludeSemantics(child: Opacity(opacity: 0, child: _text(clock))),
        Expanded(child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: center ? Alignment.center : Alignment.centerLeft,
          child: _text(label),
        )),
        _text(clock),
      ]),
    ));
  }
}
