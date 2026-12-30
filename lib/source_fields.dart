import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'app_labels.dart';
import 'keyboard_assists.dart';
import 'reader_theme.dart';

const _common = {
  'header': '请求头 JSON',
  'loginUrl': '登录地址',
  'loginUi': '登录界面',
  'jsLib': '脚本库',
  'coverDecodeJs': '封面解码',
  'concurrentRate': '并发限制',
  'variableComment': '变量说明',
};
const _details = {
  'name': '书名',
  'author': '作者',
  'kind': '分类',
  'intro': '简介',
  'wordCount': '字数',
  'lastChapter': '最新章节',
  'coverUrl': '封面地址',
};
const _results = {'bookList': '书籍列表', ..._details, 'bookUrl': '详情地址'};
const _books = {
  '基本': {
    'bookSourceName': '书源名称',
    'bookSourceUrl': '书源地址',
    'bookSourceGroup': '分组',
    'bookSourceComment': '备注',
    'loginCheckJs': '登录检查',
    'bookUrlPattern': '详情地址匹配',
    ..._common,
  },
  '搜索': {'searchUrl': '搜索地址', 'checkKeyWord': '校验关键词', ..._results},
  '发现': {'exploreUrl': '发现地址', ..._results},
  '详情': {'init': '预处理', ..._details, 'tocUrl': '目录地址', 'canReName': '允许改名', 'downloadUrls': '下载地址'},
  '目录': {
    'preUpdateJs': '更新前脚本',
    'chapterList': '章节列表',
    'chapterName': '章节名',
    'chapterUrl': '章节地址',
    'nextTocUrl': '目录下一页',
    'formatJs': '格式化脚本',
    'isVolume': '分卷',
    'updateTime': '更新时间',
    'isVip': '会员',
    'isPay': '付费',
  },
  '正文': {
    'content': '正文',
    'title': '标题',
    'nextContentUrl': '正文下一页',
    'replaceRegex': '替换规则',
    'sourceRegex': '资源正则',
    'webJs': '网页脚本',
    'imageStyle': '图片样式',
    'imageDecode': '图片解码',
    'payAction': '购买操作',
  },
};
const _feeds = {
  '基本': {
    'sourceName': '订阅名称',
    'sourceUrl': '订阅地址',
    'sourceGroup': '分组',
    'sourceIcon': '图标',
    'sortUrl': '分类',
    'sourceComment': '备注',
    ..._common,
  },
  '列表': {
    'ruleArticles': '文章列表',
    'ruleTitle': '标题',
    'ruleLink': '链接',
    'ruleImage': '图片',
    'ruleDescription': '描述',
    'rulePubDate': '日期',
    'ruleNextPage': '下一页',
  },
  '正文': {
    'ruleContent': '正文',
    'enableJs': '允许脚本',
    'loadWithBaseUrl': '按原始地址加载',
    'style': '样式',
    'injectJs': '注入脚本',
    'contentWhitelist': '白名单',
    'contentBlacklist': '黑名单',
    'shouldOverrideUrlLoading': '跳转规则',
  },
};
const _groups = ['', 'ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent'];
const _tts = {
  '语音': {
    'name': '名称',
    'url': 'HTTPS 语音地址，使用 {{speakText}} 和 {{speakSpeed}}',
    'contentType': '音频类型',
    'header': '请求头 JSON',
    'jsLib': '脚本库',
  },
};

Map editableSource(Map source, bool rss) {
  final draft = {...source};
  if (!rss) {
    for (final key in _groups.skip(1)) {
      final raw = draft[key];
      if (raw == null || raw == '') {
        draft.remove(key);
      } else if (raw is String) {
        draft[key] = jsonDecode(raw) as Map;
      }
    }
  }
  return draft;
}

Map pastedSource(String text, bool rss) {
  if (text.length > 8 << 20) throw const FormatException('来源配置过大');
  try {
    final data = jsonDecode(text);
    final row = !rss && data is List ? data.firstOrNull : data;
    if (row is! Map || importKind(row.keys.cast<String>().toList()) != (rss ? 'rssSource' : 'bookSource') ||
        row[rss ? 'sourceName' : 'bookSourceName'] is! String ||
        row[rss ? 'sourceUrl' : 'bookSourceUrl'] is! String ||
        !rss && row['bookSourceType'] != null && row['bookSourceType'] is! int) {
      throw const FormatException();
    }
    final draft = editableSource(row, rss);
    if (!rss && _groups.skip(1).any((key) => draft[key] != null && draft[key] is! Map)) {
      throw const FormatException();
    }
    return draft..removeWhere((key, _) => key.startsWith('#'));
  } catch (_) {
    // Never display clipboard contents in parser errors.
    throw FormatException(rss ? '订阅源格式不对' : '书源格式不对');
  }
}

_CodeController _controller(String key, String value) {
  final plain = const [
    'name',
    'bookSourceName',
    'sourceName',
    'bookSourceUrl',
    'sourceUrl',
    'sourceGroup',
    'bookSourceGroup',
    'contentType',
  ].contains(key);
  final js = key.toLowerCase().endsWith('js') || key == 'jsLib';
  final json = key == 'header' || key == 'loginUi' || key == 'json';
  final rules = <String, Color>{
    if (!plain && !json) r'\b(?:let|const|var|if|else|return|function|java|result)\b': const Color(0xff4984dc),
    if (!plain && !js) r'"(?:[^"\\]|\\.)*"\s*:': const Color(0xffb162a0),
    if (!plain && !js && !json) r'@(?:js:|text|src|href|html|class|id)|##|\|\||&&': const Color(0xff008e87),
  };
  return _CodeController(
    value,
    RegExp(rules.keys.map((r) => '($r)').join('|')),
    rules.values.toList(),
    plain ? 'plain' : null,
  );
}

class SourceFieldsPanel extends StatefulWidget {
  const SourceFieldsPanel({
    super.key,
    required this.original,
    required this.rss,
    this.speech = false,
    this.maxLines,
    this.save,
    this.persist,
    this.login,
    this.search,
    this.variable,
    this.clearCookies,
    this.debug,
    this.keys,
    this.scan,
    this.download,
  }) : assert(save != null || persist != null);
  final Map original;
  final bool rss, speech;
  final int? maxLines;
  final Future<void> Function(Map draft)? save;
  final Future<Map> Function(Map draft, bool changed)? persist;
  final Future<void> Function(Map source)? login, search, variable, clearCookies;
  final Future<void> Function(Map draft)? debug;
  final Future<List<Map>>? keys;
  final Future<String?> Function()? scan;
  final Future<String?> Function(String url)? download;
  @override
  State<SourceFieldsPanel> createState() => _SourceFieldsState();
}

class _SourceFieldsState extends State<SourceFieldsPanel> {
  late final tabs = widget.speech
      ? _tts
      : widget.rss
      ? _feeds
      : _books;
  late Map data = editableSource(widget.original, widget.rss || widget.speech);
  late final edits = List.generate(tabs.length, (_) => <String, String>{});
  final inputs = <(int, String), _CodeController>{};
  late int kind = (data['bookSourceType'] as int? ?? 0).clamp(0, 3);
  bool flag(String key, bool def) => data[key] == null ? def : data[key] == true || data[key] == 1;
  late bool enabled = flag('enabled', true),
      explore = flag(widget.rss ? 'singleUrl' : 'enabledExplore', !widget.rss),
      cookies = flag('enabledCookieJar', true);
  bool complete = false, busy = false;
  bool _confirming = false;
  late String _saved;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.speech) _saved = _signature(_draft());
  }

  Map _draft() => widget.speech
      ? <String, String>{for (final key in _tts.values.first.keys) key: edits.first[key] ?? data[key] ?? ''}
      : sourceDraft(data, edits, widget.rss, [enabled, explore, cookies, kind], complete);

  String _signature(Map row) {
    Map normalize(Map fields) {
      final normalized = {};
      for (final entry in fields.entries) {
        var value = entry.value;
        if (value is Map) value = normalize(value);
        if (value == null || value == '' || value is Map && value.isEmpty) continue;
        // SQLite stores the two RSS flags as integers. A checkbox edit emits booleans.
        if (widget.rss && value is int && ['enableJs', 'loadWithBaseUrl'].contains(entry.key)) value = value == 1;
        normalized[entry.key] = value;
      }
      return normalized;
    }
    return jsonEncode(normalize(row));
  }

  Future<void> _exit() async {
    if (_confirming || busy) return;
    if (_signature(_draft()) == _saved) {
      Navigator.pop(context);
      return;
    }
    _confirming = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('exit', '退出')),
        content: Text(context.label('exit_no_save', '尚未保存，是否继续编辑')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.label('yes', '是'))),
        ],
      ),
    );
    _confirming = false;
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  String value(int index, String key) {
    final item = widget.rss || widget.speech || index == 0 || key == 'searchUrl' || key == 'exploreUrl'
        ? data[key] : data[_groups[index]]?[key];
    return item is Map || item is List ? jsonEncode(item) : '${item ?? ''}';
  }

  Future<void> _paste(bool scan) async {
    var text = scan ? await widget.scan!() : (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted || scan && text == null) return;
    if (text == null || text.trim().isEmpty) throw const FormatException('剪贴板为空');
    text = text.trim();
    if (!widget.rss && widget.download != null && RegExp(r'^https?://', caseSensitive: false).hasMatch(text)) {
      text = await widget.download!(text);
      if (text == null || !mounted) return;
    }
    final row = pastedSource(text, widget.rss);
    FocusScope.of(context).unfocus();
    setState(() {
      data = row;
      if (!widget.rss) kind = (row['bookSourceType'] as int? ?? 0).clamp(0, 3);
      enabled = flag('enabled', true);
      explore = flag(widget.rss ? 'singleUrl' : 'enabledExplore', !widget.rss);
      cookies = flag('enabledCookieJar', true);
      for (final edit in edits) {
        edit.clear();
      }
      for (final item in inputs.entries) {
        item.value.text = value(item.key.$1, item.key.$2);
      }
      tab = 0;
    });
  }

  void insert(String text) {
    for (final item in inputs.entries) {
      final input = item.value;
      if (item.key.$1 != tab || !input.focus.hasFocus) continue;
      final selection = input.selection;
      final start = selection.isValid ? selection.start : input.text.length;
      input.value = TextEditingValue(
        text: input.text.replaceRange(start, selection.isValid ? selection.end : start, text),
        selection: TextSelection.collapsed(offset: start + text.length),
      );
      edits[tab][item.key.$2] = input.text;
      return;
    }
  }

  Future<void> submit(String command) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (command == '粘贴' || command == '扫码') return await _paste(command == '扫码');
      final draft = _draft();
      if (command == '复制') {
        await Clipboard.setData(ClipboardData(text: jsonEncode(draft)));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制')));
        return;
      }
      if (command == '清除 Cookie') {
        await widget.clearCookies!(draft);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已清除当前来源的 Cookie')));
        return;
      }
      var source = draft;
      if (widget.persist case final persist?) {
        final changed = _signature(draft) != _saved;
        source = await persist(draft, changed);
        if (!mounted) return;
        if (changed) draft['lastUpdateTime'] = data['lastUpdateTime'] = source['lastUpdateTime'];
        _saved = _signature(draft);
      }
      switch (command) {
        case '调试':
          await widget.debug!(source);
        case '登录':
          await widget.login!(source);
        case '搜索':
          await widget.search!(source);
        case '变量':
          await widget.variable!(source);
        case '保存':
          if (widget.persist == null) await widget.save!(draft);
          if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(MapEntry<String, String> entry) {
    final key = entry.key, index = tab;
    if (key == 'enableJs' || key == 'loadWithBaseUrl') {
      return CheckboxListTile(
        title: Text(entry.value),
        value: edits[index][key] == null ? flag(key, true) : edits[index][key] == 'true',
        onChanged: (v) => setState(() => edits[index][key] = '$v'),
      );
    }
    final input = inputs.putIfAbsent((index, key), () => _controller(key, value(index, key)));
    return TextField(
      key: ValueKey((index, key)),
      controller: input,
      focusNode: input.focus,
      readOnly: busy,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      inputFormatters: input.mode == 'plain' ? null : const [SourceIndent()],
      minLines: 1,
      maxLines: widget.speech ? null : widget.maxLines,
      style: const TextStyle(fontSize: 18),
      decoration: ruleInput(entry.value, Theme.of(context).colorScheme.primary).copyWith(helperText: key),
      onChanged: (v) => edits[index][key] = v,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.speech,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !widget.speech) _exit();
    },
    child: _editor(context),
  );

  Widget _editor(BuildContext context) {
    final rows = tabs.values.elementAt(tab).entries.toList();
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(
          widget.speech
              ? '在线朗读'
              : widget.rss
              ? '订阅源'
              : '书源',
        ),
        actions: [
          if (widget.debug != null)
            IconButton(
              tooltip: '调试',
              onPressed: busy ? null : () => submit('调试'),
              icon: const Icon(Icons.bug_report_outlined),
            ),
          IconButton(
            tooltip: '保存',
            onPressed: busy ? null : () => submit('保存'),
            icon: const Icon(Icons.save_outlined),
          ),
          PopupMenuButton<String>(
            enabled: !busy,
            tooltip: context.label('more_menu', '更多菜单'),
            onSelected: (s) {
              if (s == '自动补全') {
                setState(() => complete = !complete);
              } else {
                submit(s);
              }
            },
            itemBuilder: (_) => [
              if (widget.speech)
                const PopupMenuItem(value: '复制', child: Text('复制'))
              else ...[
                if (widget.login != null && '${edits.first['loginUrl'] ?? data['loginUrl'] ?? ''}'.trim().isNotEmpty)
                  PopupMenuItem(value: '登录', child: Text(context.label('login', '登录'))),
                if (!widget.rss && widget.search != null)
                  PopupMenuItem(value: '搜索', child: Text(context.label('search', '搜索'))),
                if (widget.clearCookies != null)
                  PopupMenuItem(value: '清除 Cookie', child: Text(context.label('cookie', '清除 Cookie'))),
                CheckedPopupMenuItem(value: '自动补全', checked: complete, child: Text(context.label('auto_complete', '自动补全'))),
                PopupMenuItem(value: '复制', child: Text(context.label('copy_source', '拷贝源'))),
                PopupMenuItem(value: '粘贴', child: Text(context.label('paste_source', '粘贴源'))),
                if (widget.variable != null)
                  PopupMenuItem(value: '变量', child: Text(context.label('set_source_variable', '设置源变量'))),
                if (widget.scan != null)
                  PopupMenuItem(value: '扫码', child: Text(context.label('import_by_qr_code', '二维码导入'))),
              ],
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!widget.speech) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (!widget.rss)
                      DropdownButton<int>(
                        value: kind,
                        items: [
                          for (final (i, label) in ['文字', '音频', '漫画', '文件'].indexed)
                            DropdownMenuItem(value: i, child: Text(label)),
                        ],
                        onChanged: (v) => setState(() => kind = v!),
                      ),
                    FilterChip(
                      label: const Text('启用'),
                      selected: enabled,
                      onSelected: (v) => setState(() => enabled = v),
                    ),
                    FilterChip(
                      label: Text(widget.rss ? '单网址' : '发现页'),
                      selected: explore,
                      onSelected: (v) => setState(() => explore = v),
                    ),
                    FilterChip(
                      label: const Text('Cookie'),
                      selected: cookies,
                      onSelected: (v) => setState(() => cookies = v),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  for (final (i, label) in tabs.keys.indexed)
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => tab = i);
                        },
                        child: Container(
                          alignment: Alignment.center,
                          height: 42,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                width: 2,
                                color: i == tab ? Theme.of(context).colorScheme.primary : Colors.transparent,
                              ),
                            ),
                          ),
                          child: Text(label),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            Expanded(
              child: ListView.builder(
                key: ValueKey(tab),
                padding: const EdgeInsets.all(12),
                itemCount: rows.length,
                itemBuilder: (_, i) => field(rows[i]),
              ),
            ),
            KeyboardBar(
              rows: widget.keys,
              insert: insert,
              help: () => ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('在规则管理的辅助按键页设置常用符号，点击符号可替换选区。'))),
            ),
          ],
        ),
      ),
    );
  }
}

class CodeEditorPanel extends StatefulWidget {
  const CodeEditorPanel({super.key, required this.code, this.save});
  final String code;
  final Future<void> Function(String code)? save;
  @override
  State<CodeEditorPanel> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditorPanel> {
  late final input = _controller('json', widget.code);
  bool busy = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await widget.save!(input.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.save == null ? '查看 JSON' : '编辑 JSON'),
      actions: [
        if (widget.save != null)
          IconButton(tooltip: '保存', onPressed: busy ? null : save, icon: const Icon(Icons.save)),
      ],
    ),
    body: SafeArea(
      child: TextField(
        controller: input,
        focusNode: input.focus,
        readOnly: widget.save == null,
        autocorrect: false,
        enableSuggestions: false,
        expands: true,
        maxLines: null,
        textAlignVertical: TextAlignVertical.top,
        inputFormatters: const [SourceIndent()],
        decoration: const InputDecoration(contentPadding: EdgeInsets.all(12)),
      ),
    ),
  );
}

class _CodeController extends TextEditingController {
  _CodeController(String value, this.pattern, this.colors, this.mode) : super(text: value);
  final RegExp pattern;
  final List<Color> colors;
  final String? mode;
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (colors.isEmpty || (withComposing && !value.composing.isCollapsed)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    var offset = 0;
    final spans = <TextSpan>[];
    for (final match in pattern.allMatches(text)) {
      if (match.start > offset) spans.add(TextSpan(text: text.substring(offset, match.start)));
      var group = 1;
      while (group < colors.length && match[group] == null) {
        group++;
      }
      final color = colors[group - 1];
      spans.add(
        TextSpan(
          text: match[0],
          style: TextStyle(color: color),
        ),
      );
      offset = match.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: spans);
  }
}

class SourceIndent extends TextInputFormatter {
  const SourceIndent();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final selection = oldValue.selection;
    final text = oldValue.text;
    if (!selection.isValid ||
        selection.start >= text.length ||
        newValue.text.length != text.length - (selection.end - selection.start) + 1 ||
        newValue.text[selection.start] != '\n') {
      return newValue;
    }
    final start = selection.start;
    var i = start - 1;
    var depth = 0;
    var last = true;
    while (i >= 0 && text[i] != '\n') {
      final char = text[i--];
      if (char == ' ' || char == '\t') continue;
      if (last && '{+-*/='.contains(char)) depth--;
      last = false;
      if (char == '(') depth--;
      if (char == ')') depth++;
    }
    var indent = '';
    if (i >= 0) {
      final begin = ++i;
      while (i < selection.end) {
        if (text[start] != '\n' && text[i] == '/' && i + 1 < selection.end) {
          i += 2;
          break;
        }
        if (text[i] != ' ' && text[i] != '\t') break;
        i++;
      }
      indent = text.substring(begin, i);
    }
    if (depth < 0) indent += '\t';
    if (indent.isEmpty) return newValue;
    return TextEditingValue(
      text: newValue.text.replaceRange(start + 1, start + 1, indent),
      selection: TextSelection.collapsed(offset: start + 1 + indent.length),
    );
  }
}
