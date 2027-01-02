import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'app_labels.dart';
import 'keyboard_assists.dart';
import 'reader_choice.dart';
import 'reader_theme.dart';
import 'source_guide.dart';
import 'source_share.dart';
import 'source_reader.dart' show videoPrefix, videoRule;
import 'url_option.dart';

const _login = {
  'loginUrl': ('login_url', '登录 URL(loginUrl)'),
  'loginUi': ('login_ui', '登录 UI（loginUi）'),
};
const _common = {
  'header': ('source_http_header', '请求头（header）'),
  'variableComment': ('variable_comment', '变量说明(variableComment)'),
  'concurrentRate': ('concurrent_rate', '并发率（concurrentRate）'),
  'jsLib': 'jsLib',
};
const _details = {
  'name': ('r_book_name', '书名规则（name）'),
  'author': ('r_author', '作者规则（author）'),
  'kind': ('rule_book_kind', '分类规则（kind）'),
  'wordCount': ('rule_word_count', '字数规则（wordCount）'),
  'lastChapter': ('rule_last_chapter', '最新章节规则（lastChapter）'),
  'intro': ('rule_book_intro', '简介规则（intro）'),
  'coverUrl': ('rule_cover_url', '封面规则（coverUrl）'),
};
const _results = {
  'bookList': ('r_book_list', '书籍列表规则（bookList）'),
  ..._details,
  'bookUrl': ('r_book_url', '详情页 URL 规则（bookUrl）'),
};
const _books = {
  '基本': {
    'bookSourceUrl': ('source_url', '源 URL（sourceUrl）'),
    'bookSourceName': ('source_name', '源名称（sourceName）'),
    'bookSourceGroup': ('source_group', '源分组（sourceGroup）'),
    'bookSourceComment': ('comment', '源注释（sourceComment）'),
    ..._login,
    'loginCheckJs': ('login_check_js', '登录检查 JS（loginCheckJs）'),
    'coverDecodeJs': ('cover_decode_js', '封面解密（coverDecodeJs）'),
    'bookUrlPattern': ('book_url_pattern', '书籍 URL 正则（bookUrlPattern）'),
    ..._common,
  },
  '搜索': {
    'searchUrl': ('r_search_url', '搜索地址（url）'),
    'checkKeyWord': ('check_key_word', '校验关键字（checkKeyWord）'),
    ..._results,
  },
  '发现': {
    'exploreUrl': ('r_find_url', '发现地址规则（url）'),
    ..._results,
  },
  '详情': {
    'init': ('rule_book_info_init', '预处理规则（bookInfoInit）'),
    ..._details,
    'tocUrl': ('rule_toc_url', '目录 URL 规则（tocUrl）'),
    'canReName': ('rule_can_re_name', '允许修改书名作者（canReName）'),
    'downloadUrls': ('download_url_rule', '下载URL规则(downloadUrls)'),
  },
  '目录': {
    'preUpdateJs': ('pre_update_js', '更新之前 JS（preUpdateJs）'),
    'chapterList': ('rule_chapter_list', '目录列表规则（chapterList）'),
    'chapterName': ('rule_chapter_name', '章节名称规则（ChapterName）'),
    'chapterUrl': ('rule_chapter_url', '章节 URL 规则（chapterUrl）'),
    'formatJs': ('format_js_rule', '格式化规则(formatJs)'),
    'isVolume': ('rule_is_volume', 'Volume 标识（isVolume）'),
    'updateTime': ('rule_update_time', '更新时间（ChapterInfo）'),
    'isVip': ('rule_is_vip', 'VIP 标识（isVip）'),
    'isPay': ('rule_is_pay', '购买标识（isPay）'),
    'nextTocUrl': ('rule_next_toc_url', '目录下一页规则（nextTocUrl）'),
  },
  '正文': {
    'content': ('rule_book_content', '正文规则（content）'),
    'title': ('rule_chapter_name', '章节名称规则（ChapterName）'),
    'nextContentUrl': ('rule_next_content', '正文下一页 URL 规则（nextContentUrl）'),
    'webJs': ('rule_web_js', 'WebView JS（webJs）'),
    'sourceRegex': ('rule_source_regex', '资源正则（sourceRegex）'),
    'replaceRegex': ('rule_replace_regex', '替换规则（replaceRegex）'),
    'imageStyle': ('rule_image_style', '图片样式（imageStyle）'),
    'imageDecode': ('rule_image_decode', '图片解密（imageDecode）'),
    'payAction': ('rule_pay_action', '购买操作（payAction）'),
  },
};
const _feeds = {
  '基本': {
    'sourceName': ('source_name', '源名称（sourceName）'),
    'sourceUrl': ('source_url', '源 URL（sourceUrl）'),
    'sourceIcon': ('source_icon', '图标（sourceIcon）'),
    'sourceGroup': ('source_group', '源分组（sourceGroup）'),
    'sourceComment': ('comment', '源注释（sourceComment）'),
    'sortUrl': ('sort_url', '分类 URL（sortUrl）'),
    ..._login,
    'coverDecodeJs': ('cover_decode_js', '封面解密（coverDecodeJs）'),
    ..._common,
  },
  '列表': {
    'ruleArticles': ('r_articles', '列表规则（ruleArticles）'),
    'ruleNextPage': ('r_next', '列表下一页规则（ruleNextArticles）'),
    'ruleTitle': ('r_title', '标题规则（ruleTitle）'),
    'rulePubDate': ('r_date', '时间规则（rulePubDate）'),
    'ruleDescription': ('r_description', '描述规则（ruleDescription）'),
    'ruleImage': ('r_image', '图片 URL 规则（ruleImage）'),
    'ruleLink': ('r_link', '链接规则（ruleLink）'),
  },
  'WEB_VIEW': {
    'enableJs': ('enable_js', '启用 JavaScript'),
    'loadWithBaseUrl': ('load_with_base_url', '加载 BaseUrl'),
    'ruleContent': ('r_content', '内容规则（ruleContent）'),
    'style': ('r_style', '样式（style）'),
    'injectJs': ('r_inject_js', '注入Js(injectJs)'),
    'contentWhitelist': ('c_whitelist', '白名单(contentWhitelist)'),
    'contentBlacklist': ('c_blacklist', '黑名单(contentBlacklist)'),
    'shouldOverrideUrlLoading': 'url跳转拦截(js, 返回true拦截,js变量url,可以通过js打开url,比如调用阅读搜索,添加书架等,简化规则写法,不用webView js注入)',
  },
};
const _videoFields = {
  '基本': {
    'sourceName': '视频源名称',
    'sourceUrl': '列表地址',
    'sortUrl': '分类地址（可选）',
    'sourceGroup': '分组（可选）',
    'sourceIcon': '图标（可选）',
  },
  '列表': {
    'ruleArticles': r'视频列表，例如 $.items',
    'ruleTitle': r'视频名称，例如 $.title',
    'ruleLink': r'视频或详情页链接，例如 $.url',
    'ruleDescription': '简介（可选）',
    'ruleImage': '封面（可选）',
    'rulePubDate': '作者或日期（可选）',
    'ruleNextPage': '下一页（可选）',
  },
  '播放': {
    'ruleContent': '详情页播放地址规则，例如 video@src',
  },
};

const _tabLabels = {
  '基本': 'source_tab_base',
  '列表': 'source_tab_list',
  '搜索': 'source_tab_search',
  '发现': 'source_tab_find',
  '详情': 'source_tab_info',
  '目录': 'source_tab_toc',
  '正文': 'source_tab_content',
};

List<String> _bookTypes(Locale locale) => switch (locale.toString()) {
  'zh_HK' => const ['文本', '音頻', '图片', '文件'],
  'zh_TW' => const ['文字', '音訊', '圖片', '資料'],
  'zh' || 'zh_CN' => const ['文本', '音频', '图片', '文件'],
  'es' => const ['Texto', 'Audio', 'Image', 'File'],
  'pt' => const ['Texto', 'Áudio', 'Image', 'File'],
  'vi' => const ['Văn bản', 'Âm thanh', 'Hình ảnh', 'Tập tin'],
  _ => const ['Text', 'Audio', 'Image', 'File'],
};

const _groups = ['', 'ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent'];
const _tts = {
  '语音': {
    'name': ('name', '名称'),
    'url': 'url',
    'contentType': 'Content-Type',
    'concurrentRate': ('concurrent_rate', '并发率（concurrentRate）'),
    ..._login,
    'loginCheckJs': ('login_check_js', '登录检查 JS（loginCheckJs）'),
    'header': ('source_http_header', '请求头（header）'),
    'jsLib': '脚本库',
  },
};

Map pastedSpeechEngine(String text) {
  if (text.length > 8 << 20) throw const FormatException('来源配置过大');
  try {
    final data = jsonDecode(text);
    final item = data is List ? data.firstOrNull : data;
    if (item is! Map || item['name'] is! String || item['url'] is! String) {
      throw const FormatException();
    }
    return {
      for (final key in _tts.values.first.keys)
        if (item[key] case final value?) key: value is String ? value : jsonEncode(value),
      'enabledCookieJar': [true, 1].contains(item['enabledCookieJar']),
    };
  } catch (_) {
    throw const FormatException('朗读引擎格式不对');
  }
}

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
    final item = !rss && data is List ? data.firstOrNull : data;
    final row = !rss && item is Map ? normalizeBookSource(item) : item;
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

class SourceFieldsPanel extends StatefulWidget {
  const SourceFieldsPanel({
    super.key,
    required this.original,
    required this.rss,
    this.speech = false,
    this.maxLines,
    this.colors,
    this.save,
    this.persist,
    this.login,
    this.speechAction,
    this.search,
    this.variable,
    this.clearCookies,
    this.debug,
    this.keys,
    this.groups,
    this.pickFile,
    this.help,
    this.showInitialHelp = false,
    this.scan,
    this.download,
  }) : assert(save != null || persist != null);
  final Map original;
  final bool rss, speech;
  final int? maxLines;
  final Map? colors;
  final Future<void> Function(Map draft)? save;
  final Future<Map> Function(Map draft, bool changed)? persist;
  final Future<void> Function(Map source)? login, search, variable, clearCookies;
  final Future<void> Function(String action)? speechAction;
  final Future<void> Function(Map draft)? debug;
  final Future<List<Map>>? keys;
  final Future<List<String>> Function()? groups;
  final Future<String?> Function()? pickFile;
  final Future<void> Function(SourceGuide guide)? help;
  final bool showInitialHelp;
  final Future<String?> Function()? scan;
  final Future<String?> Function(String url)? download;
  @override
  State<SourceFieldsPanel> createState() => _SourceFieldsState();
}

class _SourceFieldsState extends State<SourceFieldsPanel> {
  bool get video => widget.rss && videoRule(data) != null;
  Map<String, Map<String, Object>> get tabs => widget.speech
      ? _tts
      : widget.rss
      ? (video ? _videoFields : _feeds)
      : _books;
  late Map data = editableSource(widget.original, widget.rss || widget.speech);
  late final edits = List.generate(tabs.length, (_) => <String, String>{});
  final inputs = <(int, String), _CodeController>{};
  late int kind = (data['bookSourceType'] as int? ?? 0).clamp(0, 3);
  bool flag(String key, bool def) => data[key] == null ? def : data[key] == true || data[key] == 1;
  late bool enabled = flag('enabled', true),
      explore = flag(widget.rss ? 'singleUrl' : 'enabledExplore', !widget.rss),
      cookies = flag('enabledCookieJar', !widget.speech);
  bool complete = false, busy = false;
  bool _confirming = false;
  int? _speechId;
  late String _saved;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    if (widget.speech) _speechId = widget.original['id'];
    _saved = _signature(_draft());
    if (widget.showInitialHelp && widget.help != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) submit('帮助');
      });
    }
  }

  Map _draft() => widget.speech
      ? <String, dynamic>{
          for (final key in _tts.values.first.keys) key: edits.first[key] ?? value(0, key),
          'enabledCookieJar': cookies,
        }
      : sourceDraft(data, video ? [
          edits.first,
          edits[1],
          {'ruleContent': '$videoPrefix${edits.last['ruleContent'] ?? videoRule(data)}'},
        ] : edits, widget.rss, [enabled, explore, cookies, kind], complete && !video);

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
    if (video && key == 'ruleContent') return videoRule(data)!;
    final item = widget.rss || widget.speech || index == 0 || key == 'searchUrl' || key == 'exploreUrl'
        ? data[key] : data[_groups[index]]?[key];
    return item is Map || item is List ? jsonEncode(item) : '${item ?? ''}';
  }

  Future<void> _paste(bool scan) async {
    final input = scan ? await widget.scan!() : (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted || scan && input == null) return;
    if (input == null || input.trim().isEmpty) throw const FormatException('剪贴板为空');
    var text = input.trim();
    if (!widget.rss && widget.download != null) {
      // The editor also accepts a document containing another URL. Go through
      // the confirmation callback for every document and bound the chain.
      final links = <Uri>{};
      final link = RegExp(r'^https?://', caseSensitive: false);
      while (link.hasMatch(text)) {
        if (text.length > 8 << 20) throw const FormatException('来源配置过大');
        final uri = Uri.tryParse(text);
        if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
          throw const FormatException('无效的书源链接');
        }
        if (!links.add(uri) || links.length > 6) throw const FormatException('书源链接重复或过多');
        final next = await widget.download!(text);
        if (next == null || !mounted) return;
        text = next.trim();
      }
    }
    final row = widget.speech ? pastedSpeechEngine(text) : pastedSource(text, widget.rss);
    FocusScope.of(context).unfocus();
    setState(() {
      data = row;
      if (!widget.rss) kind = (row['bookSourceType'] as int? ?? 0).clamp(0, 3);
      enabled = flag('enabled', true);
      explore = flag(widget.rss ? 'singleUrl' : 'enabledExplore', !widget.rss);
      cookies = flag('enabledCookieJar', !widget.speech);
      for (final edit in edits) {
        edit.clear();
      }
      for (final item in inputs.entries) {
        item.value.text = value(item.key.$1, item.key.$2);
      }
      tab = 0;
    });
  }

  ((int, String), TextEditingValue)? _selection() {
    for (final item in inputs.entries) {
      if (item.key.$1 == tab && item.value.focus.hasFocus) return (item.key, item.value.value);
    }
    return null;
  }

  void _insert(((int, String), TextEditingValue)? target, String? text) {
    if (!mounted || busy || target == null || text == null || text.trim().isEmpty) return;
    final (key, previous) = target;
    final input = inputs[key];
    if (key.$1 != tab || input == null || input.text != previous.text) return;
    final selection = previous.selection;
    final start = selection.isValid ? selection.start : previous.text.length;
    input.value = TextEditingValue(
      text: previous.text.replaceRange(start, selection.isValid ? selection.end : start, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    edits[tab][key.$2] = input.text;
    input.focus.requestFocus();
  }

  Future<String?> _options() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return readerDialog<String>(
      context: context,
      builder: (dialog) => UrlOptionPanel(
        config: {
          'primary': theme.primaryColor.toARGB32(),
          'background': scheme.surface.toARGB32(),
          'card': theme.cardColor.toARGB32(),
          'text': scheme.onSurface.toARGB32(),
          'secondary': scheme.onSurfaceVariant.toARGB32(),
          'accent': scheme.primary.toARGB32(),
          ...?widget.colors,
          'charsets': const ['UTF-8', 'GB2312', 'GB18030', 'GBK', 'Unicode', 'UTF-16', 'UTF-16LE', 'ASCII'],
          'labels': {'title': context.label('url_option', 'URL 参数'), 'ok': context.label('dialog_confirm', '确定')},
        },
        submit: (text) => Navigator.pop(dialog, text),
      ),
    );
  }

  Future<void> _assist() async {
    if (busy) return;
    if (widget.speech) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('在规则管理的辅助按键页设置常用符号，点击符号可替换选区。')));
      return;
    }
    // Dialogs take focus. Keep the active tab, field and UTF-16 range together
    // and apply the result only if the same draft is still on screen.
    final target = _selection();
    final actions = {
      'url': '插入URL参数',
      if (widget.help != null) ...{
        SourceGuide.ruleHelp: widget.rss ? '订阅源教程' : '书源教程',
        SourceGuide.jsHelp: 'js教程',
        SourceGuide.regexHelp: '正则教程',
      },
      if (target?.$1.$2 == 'bookSourceGroup' && widget.groups != null)
        'group': '插入分组'
      else if (widget.pickFile != null && (target != null || widget.rss))
        'file': context.label('select_file', '选择文件'),
    };
    final choice = await readerChoice(context, context.label('help', '帮助'), actions.values.toList());
    if (!mounted || choice == null) return;
    try {
      switch (actions.keys.elementAt(choice)) {
        case SourceGuide guide:
          await widget.help!(guide);
        case 'url':
          _insert(target, await _options());
        case 'group':
          final names = await widget.groups!();
          if (!mounted) return;
          if (names.isEmpty) throw const FormatException('暂无分组');
          final index = await readerChoice(context, '', names);
          if (index != null) _insert(target, names[index]);
        case 'file':
          _insert(target, await widget.pickFile!());
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法打开所选项目')));
    }
  }

  Future<void> submit(String command) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (command == '粘贴' || command == '扫码') return await _paste(command == '扫码');
      if (command == '帮助') return await widget.help!(SourceGuide.ruleHelp);
      if (widget.speech && const ['header', 'remove', 'log'].contains(command)) {
        return await widget.speechAction!(command);
      }
      final draft = _draft();
      if (widget.speech && command == '登录' && draft['loginUrl'].trim().isEmpty) {
        throw const FormatException('登录url不能为空');
      }
      if (!widget.speech && const ['复制', '分享文本', '分享二维码'].contains(command)) {
        return await transferSource(context, draft, widget.rss, switch (command) {
          '分享文本' => SourceTransfer.text,
          '分享二维码' => SourceTransfer.qr,
          _ => SourceTransfer.copy,
        });
      }
      if (command == '复制') {
        return await copySpeechSource(context, draft, _speechId);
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
        if (widget.speech) _speechId = source['id'];
        if (changed && !widget.speech) draft['lastUpdateTime'] = data['lastUpdateTime'] = source['lastUpdateTime'];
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
          if (!mounted) return;
          if (widget.speech) {
            // HttpTtsEditDialog stays open for another edit or a login.
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(const SnackBar(content: Text('保存成功'), duration: Duration(seconds: 2)));
          } else {
            Navigator.pop(context);
          }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is FormatException ? e.message : '$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _flag(String label, bool checked, ValueChanged<bool> change, {bool full = false}) {
    final colors = Theme.of(context).colorScheme;
    final text = Text(label, style: TextStyle(fontSize: 14, color: _ink ?? colors.onSurface));
    return MergeSemantics(child: InkWell(
      onTap: busy ? null : () => change(!checked),
      child: SizedBox(height: full ? 44 : 32, child: Row(mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min, children: [
        SizedBox.square(dimension: 32, child: Checkbox(
          activeColor: _accent,
          value: checked,
          onChanged: busy ? null : (v) => change(v!),
        )),
        if (full) Expanded(child: text) else text,
      ])),
    ));
  }

  Color get _accent => widget.colors?['accent'] == null
      ? Theme.of(context).colorScheme.primary : Color(widget.colors!['accent']);
  Color? get _ink => widget.colors?['text'] == null ? null : Color(widget.colors!['text']);
  Color _muted(double opacity) =>
      (_ink ?? Theme.of(context).colorScheme.onSurface).withValues(alpha: opacity);

  Widget _flags() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(children: [
      if (!widget.rss) ...[
        Text(context.label('book_type', '类型：'), style: TextStyle(fontSize: 14, letterSpacing: 0, color: _muted(.625))),
        DropdownButtonHideUnderline(child: DropdownButton<int>(
          value: kind,
          isDense: true,
          padding: const EdgeInsetsDirectional.only(start: 8, end: 12),
          style: TextStyle(color: _ink ?? Theme.of(context).colorScheme.onSurface, fontSize: 16),
          items: [
            for (final (i, label) in _bookTypes(Localizations.localeOf(context)).indexed)
              DropdownMenuItem(value: i, child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 52), child: Text(label),
              )),
          ],
          onChanged: busy ? null : (v) => setState(() => kind = v!),
        )),
      ],
      _flag(context.label('is_enable', '启用'), enabled, (v) => setState(() => enabled = v)),
      if (!video) _flag(widget.rss ? context.label('single_url', '单 URL') : context.label('discovery', '发现'),
          explore, (v) => setState(() => explore = v)),
      if (!video) _flag(context.label('auto_save_cookie', 'CookieJar'), cookies, (v) => setState(() => cookies = v)),
    ]),
  );

  Widget _tabs() => DecoratedBox(
    // Android's raised TabLayout has a soft edge on both sides of the strip.
    decoration: const BoxDecoration(boxShadow: [
      BoxShadow(color: Color(0x18000000), blurRadius: .5),
      BoxShadow(color: Color(0x20000000), blurRadius: 3, offset: Offset(0, 1)),
    ]),
    child: Material(
      color: widget.colors?['background'] == null ? Theme.of(context).colorScheme.surface : Color(widget.colors!['background']),
      child: Row(children: [
        for (final (i, label) in tabs.keys.indexed)
          Expanded(child: Semantics(
            selected: i == tab,
            button: true,
            child: InkWell(
              onTap: busy ? null : () {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => tab = i);
              },
              child: Container(
                alignment: Alignment.center,
                height: 36,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(width: 2, color: i == tab ? _accent : Colors.transparent)),
                ),
                child: Text(context.label(_tabLabels[label] ?? label, label),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.w500,
                      color: i == tab ? _ink : _muted(.7))),
              ),
            ),
          )),
      ]),
    ),
  );

  Widget field(MapEntry<String, Object> entry) {
    final key = entry.key, index = tab;
    final label = switch (entry.value) {
      (String resource, String fallback) => context.label(resource, fallback),
      final raw => raw as String,
    };
    if (key == 'enableJs' || key == 'loadWithBaseUrl') {
      final checked = edits[index][key] == null ? flag(key, true) : edits[index][key] == 'true';
      return Padding(padding: const EdgeInsets.all(3), child: Column(children: [
        _flag(label, checked, (v) => setState(() => edits[index][key] = '$v'), full: true),
        Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ]));
    }
    final input = inputs.putIfAbsent((index, key), () => _CodeController(
      value(index, key),
      plain: widget.speech && const ['name', 'contentType', 'concurrentRate'].contains(key),
      syntax: widget.speech ? key : null,
    ));
    final decoration = ruleInput(label, _accent);
    final field = TextField(
      key: ValueKey((index, key)),
      controller: input,
      focusNode: input.focus,
      readOnly: busy,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      inputFormatters: input.plain ? null : const [SourceIndent()],
      minLines: 1,
      maxLines: widget.speech ? null : widget.maxLines,
      // CodeView allows fallback glyphs to contribute their own line height.
      // Latin input occupies a 48dp field and CJK can expand it by a pixel.
      strutStyle: widget.speech ? null : const StrutStyle(forceStrutHeight: false),
      textAlignVertical: widget.speech ? null : const TextAlignVertical(y: .5),
      style: TextStyle(fontSize: 18, color: _ink),
      cursorColor: _accent,
      decoration: widget.speech ? decoration : decoration.copyWith(
        helperText: video && key == 'ruleContent' ? '列表已给出播放直链时留空。只需提取地址，无需编写播放器或网页。' : null,
        helperMaxLines: 3,
        alignLabelWithHint: true,
        constraints: const BoxConstraints(minHeight: 48),
        contentPadding: const EdgeInsets.only(bottom: 5.5),
        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: _muted(.6))),
      ),
      onChanged: (v) => edits[index][key] = v,
    );
    if (widget.speech) return field;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 7),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(
          color: _muted(.095), width: 1 / MediaQuery.devicePixelRatioOf(context),
        ))),
        child: Padding(padding: const EdgeInsets.only(bottom: 1), child: field),
      ),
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
    final menuText = _ink ?? Theme.of(context).colorScheme.onSurface;
    final foreground = Theme.of(context).appBarTheme.foregroundColor;
    final icon = foreground?.withValues(alpha: .7);
    // A modal already dims the editor. Preserve the action tint behind it.
    final coveredTint = busy && ModalRoute.isCurrentOf(context) == false ? foreground : null;
    return Scaffold(
      backgroundColor: widget.colors?['background'] == null ? null : Color(widget.colors!['background']),
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: Navigator.canPop(context) ? BackButton(color: icon) : null,
        titleSpacing: widget.rss ? 0 : null,
        title: Text(
          widget.speech
              ? context.label('speak_engine', '朗读引擎')
              : widget.rss
              ? (video ? '编辑视频源' : context.label('rss_source_edit', '编辑订阅源'))
              : context.label('edit_book_source', '编辑书源'),
          maxLines: 1, overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: context.label('action_save', '保存'),
            disabledColor: coveredTint,
            onPressed: busy ? null : () => submit('保存'),
            icon: const ImageIcon(AssetImage('assets/navigation/save.png')),
          ),
          if (widget.debug != null)
            IconButton(
              tooltip: context.label('debug_source', '调试'),
              disabledColor: coveredTint,
              onPressed: busy ? null : () => submit('调试'),
              icon: const Icon(Icons.bug_report),
            ),
          SizedBox(width: 40, child: readerMenuButton<String>(
            enabled: !busy,
            icon: Transform.translate(offset: const Offset(-2, 0), child: Icon(Icons.more_vert, color: icon)),
            color: widget.colors?['background'] == null ? null : Color(widget.colors!['background']),
            tooltip: context.label('more_options', '更多菜单'),
            onSelected: (s) {
              if (s == '自动补全') {
                setState(() => complete = !complete);
              } else {
                submit(s);
              }
            },
            itemBuilder: (_) => [
              if (widget.speech) ...[
                if (widget.login != null) readerMenuOption(menuText, '登录', context.label('login', '登录')),
                if (widget.speechAction != null) ...[
                  readerMenuOption(menuText, 'header', context.label('show_login_header', '查看登录头')),
                  readerMenuOption(menuText, 'remove', context.label('del_login_header', '删除登录头')),
                ],
                readerMenuOption(menuText, '复制', context.label('copy_source', '拷贝源')),
                readerMenuOption(menuText, '粘贴', context.label('paste_source', '粘贴源')),
                if (widget.speechAction != null) readerMenuOption(menuText, 'log', context.label('log', '日志')),
                if (widget.help != null) readerMenuOption(menuText, '帮助', context.label('help', '帮助')),
              ] else ...[
                if (widget.login != null && '${edits.first['loginUrl'] ?? data['loginUrl'] ?? ''}'.trim().isNotEmpty)
                  readerMenuOption(menuText, '登录', context.label('login', '登录')),
                if (!widget.rss && widget.search != null)
                  readerMenuOption(menuText, '搜索', context.label('search', '搜索')),
                if (widget.clearCookies != null)
                  readerMenuOption(menuText, '清除 Cookie', context.label('cookie', '清除 Cookie')),
                if (!video) readerMenuOption(menuText, '自动补全', context.label('auto_complete', '自动补全'),
                    checked: complete, checkColor: complete ? _accent : null),
                readerMenuOption(menuText, '复制', context.label('copy_source', '拷贝源')),
                readerMenuOption(menuText, '粘贴', context.label('paste_source', '粘贴源')),
                if (widget.variable != null)
                  readerMenuOption(menuText, '变量', context.label('set_source_variable', '设置源变量')),
                if (widget.scan != null)
                  readerMenuOption(menuText, '扫码', context.label('import_by_qr_code', '二维码导入')),
                readerMenuOption(menuText, '分享二维码', context.label('qr_share', '二维码分享')),
                readerMenuOption(menuText, '分享文本', context.label('str_share', '字符串分享')),
                if (widget.help != null)
                  readerMenuOption(menuText, '帮助', context.label('help', '帮助')),
              ],
            ],
          )),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!widget.speech) ...[_flags(), _tabs()],
            Expanded(
              child: ListView.builder(
                key: ValueKey(tab),
                padding: widget.speech ? const EdgeInsets.all(12) : EdgeInsets.zero,
                itemCount: rows.length,
                itemBuilder: (_, i) => field(rows[i]),
              ),
            ),
            KeyboardBar(
              rows: widget.keys,
              insert: (text) => _insert(_selection(), text),
              help: _assist,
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
  late final input = _CodeController(widget.code);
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
  _CodeController(String value, {this.plain = false, this.syntax}) : super(text: value);

  // BookSourceEditAdapter, RssSourceEditAdapter and CodeDialog all use CodeViewExtensions.
  static final _syntax = RegExp(
    r'(\|\||&&|%%|@js:|@Json:|@css:|@@|@XPath:|\|::|!=|[:=><%+^&?*-])'
    r'|("[A-Za-z0-9]*":|["{}\[\]])|(\\n)|(var)',
  );
  static final _json = RegExp(r'("[A-Za-z0-9]*":|["{}\[\]])');
  static final _js = RegExp(r'(\|::|!=|[:=><%+^&?*-])|(\\n)|(var)');
  static const _colors = [Color(0xffe65100), Color(0xff1565c0), Color(0xff607d8b), Color(0xff039be5)];
  final bool plain;
  final String? syntax;
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (plain || text.isEmpty || text.length > 1024 || (withComposing && !value.composing.isCollapsed)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    var offset = 0;
    final spans = <TextSpan>[];
    final pattern = switch (syntax) {
      'loginUi' => _json,
      'loginCheckJs' => _js,
      _ => _syntax,
    };
    for (final match in pattern.allMatches(text)) {
      var group = 1;
      while (group < match.groupCount && match[group] == null) {
        group++;
      }
      if (syntax == 'loginUi' || syntax == 'loginCheckJs' && group > 1) group++;
      if (match.start > offset) spans.add(TextSpan(text: text.substring(offset, match.start)));
      final color = _colors[group - 1];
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
