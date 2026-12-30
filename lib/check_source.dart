import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart' show Library, sourceCheckKeys, sourceCheckSeconds, sourceChecks;
import 'app_labels.dart';
import 'reader_theme.dart';
import 'source_reader.dart' show SourceRequestGroup, checkSource, sourceTimeLog;

class SourceCheckRun {
  final _requests = SourceRequestGroup();
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _requests.cancel();
  }

  Future<({Map row, String message, bool invalid})?> check(Library db, Map row, bool rss, Map options,
      ValueChanged<String> progress) async {
    if (_cancelled) return null;
    final current = await db.source(rss, row[rss ? 'sourceUrl' : 'bookSourceUrl']);
    if (_cancelled) return null;
    if (!mapEquals(current, row)) throw const FormatException('来源已变更，请刷新');
    final source = await db.runtimeSource(current);
    if (_cancelled) return null;
    final timeout = Duration(seconds: sourceCheckSeconds(options['seconds']) ?? 180);
    final watch = Stopwatch()..start();
    bool active() => !_cancelled && watch.isRunning && watch.elapsed < timeout;
    void step(String label) {
      if (active()) progress(sourceTimeLog(watch.elapsedMilliseconds, label));
    }
    step('开始校验');
    List<String> issues;
    try {
      issues = await _requests.run(() => checkSource(source, rss, options, active, step: step), timeout: timeout);
      if (watch.elapsed >= timeout) issues = ['校验超时'];
    } on TimeoutException {
      issues = ['校验超时'];
    } catch (error) {
      // Never copy request URLs, credentials or raw script errors to source comments.
      issues = [error is FormatException && error.message.contains('脚本') ? 'js失效' : '网站失效'];
    } finally {
      watch.stop();
    }
    if (_cancelled) return null;
    final elapsed = watch.elapsedMilliseconds;
    final saved = rss ? row : await db.recordSourceCheck(row, elapsed, timeout, options, issues);
    if (_cancelled) return null;
    final failed = issues.where((label) => label.contains('失效') || label == '校验超时').join(', ');
    return (
      row: saved, invalid: failed.contains('失效'),
      message: sourceTimeLog(elapsed, failed.isEmpty ? '校验成功' : '校验失败:$failed'),
    );
  }
}

String checkItemLabel(BuildContext context, String key) => switch (key) {
  'search' => context.label('search', '搜索'),
  'discover' => context.label('discovery', '发现'),
  'info' => context.label('source_tab_info', '详情'),
  'chapters' => context.label('chapter_list', '目录'),
  'content' => context.label('main_body', '正文'),
  _ => throw ArgumentError.value(key),
};

String checkSourceSummary(BuildContext context, Map options) {
  final items = [for (final key in sourceCheckKeys) if (options[key] == true) checkItemLabel(context, key)];
  return context.label('check_source_config_summary', '校验超时：%1\$s秒\n校验项目：%2\$s')
      .replaceAll(r'%1$s', options['seconds']).replaceAll(r'%2$s', ' ${items.join(' ')}');
}

Future<String?> sourceCheckKeyword(BuildContext context, Map colors, String keyword, Future<void> Function()? configure) =>
    showDialog<String>(
      context: context,
      builder: (dialog) => readerAlert(colors, context.label('search_book_key', '搜索书名、作者'),
          TextFormField(
            initialValue: keyword,
            decoration: const InputDecoration(hintText: 'search word'),
            onChanged: (value) => keyword = value,
            onFieldSubmitted: (value) => Navigator.pop(dialog, value),
          ), [
        if (configure != null)
          TextButton(onPressed: configure, child: Text(context.label('check_source_config', '校验设置'))),
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('cancel', '取消'))),
        TextButton(onPressed: () => Navigator.pop(dialog, keyword), child: Text(context.label('ok', '确认'))),
      ]),
    );

class CheckSourcePanel extends StatefulWidget {
  const CheckSourcePanel({super.key, required this.submit, this.initial = const {}, this.colors});
  final Map initial;
  final Map? colors;
  final ValueChanged<Map?> submit;

  @override
  State<CheckSourcePanel> createState() => _CheckSourceState();
}

class _CheckSourceState extends State<CheckSourcePanel> {
  late final _initial = sourceChecks(widget.initial);
  late final _seconds = TextEditingController(text: _initial['seconds']);
  late final _checked = {for (final key in sourceCheckKeys) key: _initial[key] as bool};
  String? _error;

  void _submit() {
    final seconds = sourceCheckSeconds(_seconds.text);
    if (seconds == null) {
      setState(() => _error = _seconds.text.isEmpty
          ? context.label('cannot_empty', '输入不能为空') : "${context.label('timeout', '超时')} > 0");
      return;
    }
    widget.submit({'seconds': '$seconds', ..._checked});
  }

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
    final accent = widget.colors == null ? colors.primary : Color(widget.colors!['accent']);
    final labels = {
      'title': context.label('check_source_config', '校验设置'),
      'timeout': context.label('check_source_timeout', '单个书源校验超时（秒）'),
      'items': context.label('check_source_item', '校验项目'),
      for (final key in sourceCheckKeys) key: checkItemLabel(context, key),
      'cancel': context.label('cancel', '取消'),
      'ok': context.label('ok', '确定'),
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
                  labels[key]!,
                  style: TextStyle(fontSize: 14, color: enabled ? colors.onSurface : colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: widget.colors == null ? colors.surface : Color(widget.colors!['background']),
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
                title: Text(labels['title']!),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
              child: TextField(
                controller: _seconds,
                keyboardType: TextInputType.number,
                style: TextStyle(fontSize: 18, color: colors.onSurface),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) { if (_error != null) setState(() => _error = null); },
                decoration: ruleInput(labels['timeout']!, accent).copyWith(errorText: _error),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(labels['items']!, style: TextStyle(color: accent, fontSize: 14)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(alignment: WrapAlignment.spaceBetween, children: sourceCheckKeys.map(option).toList()),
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
                      onPressed: action == 'cancel' ? () => widget.submit(null) : _submit,
                      child: Text(labels[action]!),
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
