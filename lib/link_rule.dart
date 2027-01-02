import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_labels.dart';
import 'direct_link.dart';
import 'reader_theme.dart';
import 'share_json.dart';

Map<String, dynamic>? coverRuleFields(Object? value) {
  if (value case {'searchUrl': String url, 'coverRule': String rule, 'enable': bool enabled}) {
    if (url.trim().isNotEmpty && rule.trim().isNotEmpty && url.length + rule.length <= 256 << 10) {
      return {'searchUrl': url.trim(), 'coverRule': rule.trim(), 'enable': enabled};
    }
  }
  return null;
}

Future<Map<String, dynamic>?> editCoverRule(BuildContext context, Map colors, Map rule, {bool restore = false}) {
  final config = {
    ...colors,
    'current': {'url': rule['searchUrl'], 'rule': rule['coverRule'], 'enable': rule['enable']},
    'restore': restore,
    'warning': restore
        ? '备份中包含封面规则。确认后替换当前规则，请核对网址和脚本。启用后会把缺少封面的书名发给该网站。'
        : '启用后，进入没有封面的书籍详情时会将书名发给指定网站。',
    'labels': {
      'title': context.label('cover_config', '封面设置'),
      'enable': context.label('enable', '启用'),
      'url': context.label('r_search_url', '搜索地址'),
      'rule': context.label('rule_cover_url', '封面规则'),
      if (!restore) 'reset': context.label('btn_default_s', '默认'),
      'cancel': context.label('cancel', '取消'),
      'ok': context.label('ok', '确认'),
    },
  };
  return readerDialog<Map<String, dynamic>>(
    context: context,
    builder: (dialog) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
      elevation: 20,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(width: double.infinity, child: LinkRulePanel(cover: true, config: config)),
    ),
  );
}

/// A backup can contain a script and a new upload destination. Restoring
/// other settings never grants permission to replace this one silently.
Future<String> restoreDirectLinkRule(BuildContext context, Object? value) async {
  final labels = context.dependOnInheritedWidgetOfExactType<AppLabels>()?.labels;
  String status(String key, String fallback) => ' ${labels?[key] ?? fallback}';
  try {
    final rule = DirectLinkRule.fromJson(value);
    if (await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.label('direct_link_upload_rule', '直链上传规则')),
        scrollable: true,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(dialog.label('upload_restore_warning', '备份中包含直链上传规则。恢复后会替换当前规则，只恢复你信任的上传地址和脚本。')),
          const SizedBox(height: 12),
          SelectableText(const JsonEncoder.withIndent('  ').convert(rule.toJson())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('upload_keep', '保留当前规则'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('upload_restore', '恢复上传规则'))),
        ],
      ),
    ) != true || !context.mounted) {
      return status('upload_kept', '已保留当前直链上传规则。');
    }
    await rule.save();
    return status('upload_restored', '已恢复直链上传规则。');
  } on FormatException {
    return status('upload_skipped', '已跳过无效的直链上传规则。');
  } catch (_) {
    return status('upload_storage_error', '无法保存直链上传规则，请检查安全存储。');
  }
}

Future<void> editDirectLinkRule(BuildContext context, Map colors) async {
  final defaults = await DirectLinkRule.defaults();
  DirectLinkRule current;
  var invalid = false;
  try {
    current = await DirectLinkRule.load();
  } on FormatException {
    // A malformed local rule must still be repairable. Sharing never falls
    // back to a different destination on a parse error.
    current = defaults.first;
    invalid = true;
  }
  if (!context.mounted) return;
  final config = {
    ...colors,
    'current': current.fields,
    if (invalid) 'warning': context.label('upload_unreadable', '已保存的规则无法读取，暂时显示默认规则。确认保存后才会替换原规则。'),
    'defaults': [for (final rule in defaults) rule.fields],
    'labels': {
      'title': context.label('direct_link_upload_config', '直链上传配置'),
      'url': context.label('upload_url', '上传 URL'),
      'rule': context.label('download_url_rule', '下载 URL 规则'),
      'summary': context.label('summary', '注释'),
      'compress': context.label('is_compress', '是否压缩'),
      'test': context.label('test', '测试'),
      'copy': context.label('copy_rule', '拷贝规则'),
      'paste': context.label('paste_rule', '粘贴规则'),
      'defaults': context.label('import_default_rule', '导入默认规则'),
      'copyText': context.label('copy_text', '拷贝内容'),
      'more': context.label('more', '更多'),
      'cancel': context.label('cancel', '取消'),
      'ok': context.label('ok', '确认'),
    },
  };
  await showDialog<void>(context: context, builder: (dialog) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
    clipBehavior: Clip.antiAlias,
    child: SizedBox(width: 560, child: LinkRulePanel(config: config)),
  ));
}

class LinkRulePanel extends StatefulWidget {
  const LinkRulePanel({super.key, this.cover = false, this.config});

  final bool cover;
  final Map? config;

  @override
  State<LinkRulePanel> createState() => _LinkRuleState();
}

class _LinkRuleState extends State<LinkRulePanel> {
  late final _channel = MethodChannel(widget.cover ? 'funread/coverRule' : 'funread/uploadRule');
  late final _option = widget.cover ? 'enable' : 'compress';
  final _fields = <String, TextEditingController>{};
  final _form = GlobalKey();
  bool _checked = false;
  bool _testing = false;
  int _height = 0;
  late final _config = _load();
  Future<Map?> _load() async {
    final config = widget.config ?? await _channel.invokeMapMethod('config');
    final row = widget.cover && widget.config == null ? await _channel.invokeMapMethod('load') : config?['current'];
    if (mounted && row != null) _fill(row);
    return config;
  }

  void _fill(Map row) {
    for (final key in ['url', 'rule', if (!widget.cover) 'summary']) {
      _fields.putIfAbsent(key, TextEditingController.new).text = row[key] ?? '';
    }
    _checked = row[_option] == true;
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map get _values => {
    for (final field in _fields.entries) field.key: field.value.text,
    _option: _checked,
  };

  Future<void> _menu(String action, List defaults) async {
    if (widget.config != null && action != 'defaults') {
      try {
        if (action == 'copy') {
          await Clipboard.setData(ClipboardData(text: jsonEncode(DirectLinkRule.fromFields(_values))));
        } else {
          final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
          if (text == null || text.length > 256 << 10) throw const FormatException();
          final rule = DirectLinkRule.fromJson(jsonDecode(text));
          if (mounted) setState(() => _fill(rule.fields));
        }
      } catch (e) {
        if (mounted) await _error(action == 'paste' ? context.label('upload_paste_error', '剪贴板为空或格式不对') : e);
      }
      return;
    }
    if (action == 'copy') {
      await _channel.invokeMethod('copy', _values);
      return;
    }
    final row = action == 'paste' ? await _channel.invokeMapMethod('paste')
        : await showDialog<Map>(context: context, builder: (context) => SimpleDialog(
          children: [
            for (final item in defaults) SimpleDialogOption(
              onPressed: () => Navigator.pop(context, item), child: Text(item['summary'])),
          ],
        ));
    if (mounted && row != null) setState(() => _fill(row));
  }

  Future<void> _error(Object error) async {
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
      scrollable: true,
      content: Text(error is FormatException ? error.message : error is String ? error :
          dialog.label('upload_rule_error', '无法处理直链上传规则')),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('ok', '确认')))],
    ));
  }

  Future<void> _save() async {
    if (widget.config == null) return _channel.invokeMethod('save', _values);
    if (widget.cover) {
      final rule = coverRuleFields({
        'enable': _checked, 'searchUrl': _fields['url']!.text, 'coverRule': _fields['rule']!.text,
      });
      if (rule == null) return _error('搜索地址和封面规则不能为空或过长');
      Navigator.pop(context, rule);
      return;
    }
    if (_testing) return;
    setState(() => _testing = true);
    try {
      await DirectLinkRule.fromFields(_values).save();
      if (mounted && ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
    } catch (error) {
      await _error(error);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _test(Map labels) async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final result = widget.config == null
          ? await _channel.invokeMethod<String>('test', _values)
          : await confirmDirectLink(context, DirectLinkRule.fromFields(_values), 'test.json', utf8.encode('{}'));
      if (result == null || !mounted) return;
      await showDialog<void>(context: context, builder: (context) => AlertDialog(
        title: Text(context.label('upload_result', 'result')), content: SingleChildScrollView(child: Text(result)),
        actions: [
          TextButton(onPressed: () {
            if (widget.config == null) {
              _channel.invokeMethod('copyText', result);
            } else {
              Clipboard.setData(ClipboardData(text: result));
            }
            Navigator.pop(context);
          }, child: Text(labels['copyText'])),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(labels['ok'])),
        ],
      ));
    } catch (error) {
      await _error(error);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'] as Map;
      final accent = Color(config['accent']);
      final text = Color(config['text']);
      final cover = widget.cover && widget.config != null;
      final warn = !cover || config['restore'] == true || config['current']?['enable'] == true || _checked;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.config != null) return;
        final height = _form.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod('height', height + 104);
        }
      });
      Widget button(String key, VoidCallback? action) => TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.all(12),
          tapTargetSize: cover ? MaterialTapTargetSize.shrinkWrap : null,
          textStyle: cover ? const TextStyle(fontSize: 14, height: 22 / 14, letterSpacing: 0) : null,
        ),
        child: Text(labels[key], style: TextStyle(color: cover && key == 'cancel'
            ? Color(config['secondary'] ?? 0xa6000000) : accent)),
      );
      void enable(bool value) {
        FocusScope.of(context).unfocus();
        setState(() => _checked = value);
        if (value && !warn) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_form.currentContext case final form?) Scrollable.ensureVisible(form);
          });
        }
      }
      final option = ListTileTheme.merge(minLeadingWidth: 32, horizontalTitleGap: 0,
        child: CheckboxListTile(value: _checked, onChanged: (value) => setState(() => _checked = value!),
          contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
          activeColor: accent, dense: true,
          title: Text(labels[_option], style: TextStyle(color: text, fontSize: 14))));
      final cancel = button('cancel', () => widget.config == null ? _channel.invokeMethod('cancel') : Navigator.pop(context));
      final ok = button('ok', _testing ? null : _save);
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(mainAxisSize: widget.config == null ? MainAxisSize.max : MainAxisSize.min, children: [
          SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
            elevation: cover ? 0 : null,
            title: Text(labels['title'], style: cover
                ? const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0) : null), actions: [
              if (!widget.cover) PopupMenuButton<String>(tooltip: labels['more'], onSelected: (key) => _menu(key, config['defaults']),
                itemBuilder: (_) => [
                  for (final key in ['copy', 'paste', 'defaults']) PopupMenuItem(value: key, child: Text(labels[key])),
                ]),
            ])),
          Flexible(fit: widget.config == null ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(child: Padding(key: _form, padding: const EdgeInsets.all(16),
            child: Column(children: [
              if (config['warning'] case final String warning when warn) Text(warning),
              if (cover) Align(alignment: AlignmentDirectional.centerStart, child: MergeSemantics(
                child: InkWell(onTap: () => enable(!_checked), child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox.square(dimension: 32, child: Checkbox(
                    value: _checked, activeColor: accent, onChanged: (value) => enable(value!),
                  )),
                  Flexible(child: Text(labels[_option], style: TextStyle(color: text, fontSize: 14, letterSpacing: 0))),
                ])),
              )) else if (widget.cover) option,
              for (final field in _fields.entries) Padding(padding: EdgeInsets.fromLTRB(4, 3, 4, cover ? 0 : 1), child: TextField(
                controller: field.value, maxLines: null, cursorColor: accent, autocorrect: false,
                style: TextStyle(fontSize: 18, height: 1.17, color: text, letterSpacing: cover ? 0 : null),
                decoration: ruleInput(labels[field.key], accent).copyWith(
                  alignLabelWithHint: cover ? true : null,
                  contentPadding: cover ? const EdgeInsets.only(top: 6, bottom: 4.5) : null,
                  enabledBorder: cover ? UnderlineInputBorder(
                    borderSide: BorderSide(color: text.withValues(alpha: .55)),
                  ) : null,
                ))),
              if (!widget.cover) option,
            ])))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: OverflowBar(
            alignment: cover && labels['reset'] == null ? MainAxisAlignment.end : MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end, children: [
            if (widget.cover) ...[
              if (labels['reset'] != null)
                button('reset', () => widget.config == null
                    ? _channel.invokeMethod('reset') : Navigator.pop(context, <String, dynamic>{})),
            ]
            else button('test', _testing ? null : () => _test(labels)),
            if (cover) Wrap(alignment: WrapAlignment.end, children: [cancel, ok])
            else ...[cancel, ok],
          ])),
        ])));
    },
  );
}
