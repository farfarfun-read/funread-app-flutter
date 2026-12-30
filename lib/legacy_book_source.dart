import 'dart:convert';

// ImportOldData converts the old flat rule fields before previewing a book source.
// This is text conversion only. In particular, inline scripts are never evaluated.
Map normalizeBookSource(Map row) {
  if (!row.containsKey('bookSourceUrl') || !row.containsKey('ruleSearchUrl') && !row.containsKey('ruleFindUrl')) {
    return row;
  }
  String? text(String key) => switch (row[key]) {
    null => null,
    String value => value,
    num value => '$value',
    bool value => '$value',
    _ => throw const FormatException('旧书源字段格式无效'),
  };
  if (row['bookSourceUrl'] is! String) throw const FormatException('书源地址无效');
  final ua = text('httpUserAgent');
  final explore = _urls(text('ruleFindUrl'));
  Map listing(String prefix) => {
    'bookList': ?_rule(text('${prefix}List')),
    'name': ?_rule(text('${prefix}Name')),
    'author': ?_rule(text('${prefix}Author')),
    'intro': ?_rule(text('${prefix}Introduce')),
    'kind': ?_rule(text('${prefix}Kind')),
    'bookUrl': ?_rule(text('${prefix}NoteUrl')),
    'coverUrl': ?_rule(text('${prefix}CoverUrl')),
    'lastChapter': ?_rule(text('${prefix}LastChapter')),
  };
  var content = _rule(text('ruleBookContent')) ?? '';
  if (content.startsWith(r'$') && !content.startsWith(r'$.')) content = content.substring(1);
  return {
    'bookSourceUrl': row['bookSourceUrl'],
    'bookSourceName': text('bookSourceName') ?? '',
    for (final field in ['bookSourceGroup', 'loginUrl', 'loginUi', 'loginCheckJs', 'coverDecodeJs'])
      field: ?text(field),
    'bookSourceComment': text('bookSourceComment') ?? '',
    'bookUrlPattern': ?text('ruleBookUrlPattern'),
    'customOrder': int.tryParse(text('serialNumber') ?? '') ?? 0,
    if (ua != null && ua.isNotEmpty) 'header': _json({'User-Agent': ua}),
    'bookSourceType': text('bookSourceType') == 'AUDIO' ? 1 : 0,
    'enabled': bool.tryParse(text('enable') ?? '', caseSensitive: false) ?? true,
    'enabledExplore': explore != null && explore.trim().isNotEmpty,
    'enabledCookieJar': true,
    'respondTime': 180000,
    'weight': 0,
    'lastUpdateTime': 0,
    'searchUrl': ?_url(text('ruleSearchUrl')),
    'exploreUrl': ?explore,
    'ruleSearch': listing('ruleSearch'),
    'ruleExplore': listing('ruleFind'),
    'ruleBookInfo': {
      'init': ?_rule(text('ruleBookInfoInit')),
      'name': ?_rule(text('ruleBookName')),
      'author': ?_rule(text('ruleBookAuthor')),
      'intro': ?_rule(text('ruleIntroduce')),
      'kind': ?_rule(text('ruleBookKind')),
      'coverUrl': ?_rule(text('ruleCoverUrl')),
      'lastChapter': ?_rule(text('ruleBookLastChapter')),
      'tocUrl': ?_rule(text('ruleChapterUrl')),
    },
    'ruleToc': {
      'chapterList': ?_rule(text('ruleChapterList')),
      'chapterName': ?_rule(text('ruleChapterName')),
      'chapterUrl': ?_rule(text('ruleContentUrl')),
      'nextTocUrl': ?_rule(text('ruleChapterUrlNext')),
    },
    'ruleContent': {
      'content': content,
      'replaceRegex': ?_rule(text('ruleBookContentReplace')),
      'nextContentUrl': ?_rule(text('ruleContentUrlNext')),
    },
  };
}

String _json(Map values) => const JsonEncoder.withIndent('  ').convert(values)
    .replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');

final _verbatim = RegExp(r'^(?:@css:|@xpath:|//|##|:)|@js:|<js>', caseSensitive: false);

String? _rule(String? old) {
  if (old == null || old.trim().isEmpty) return null;
  final reverse = old.startsWith('-');
  var rule = reverse ? old.substring(1) : old;
  final all = rule.startsWith('+');
  if (all) rule = rule.substring(1);
  if (!_verbatim.hasMatch(rule)) {
    // The Android converter expands a single # from the original expression.
    if (rule.contains('#') && !rule.contains('##')) rule = old.replaceAll('#', '##');
    if (rule.contains('|') && !rule.contains('||')) {
      final regex = rule.indexOf('##');
      final end = regex < 0 ? rule.length : regex;
      rule = rule.substring(0, end).replaceAll('|', '||') + rule.substring(end);
    }
    if (!rule.contains('&&') && !rule.contains('http') && !rule.startsWith('/')) {
      rule = rule.replaceAll('&', '&&');
    }
  }
  if (all) rule = '+$rule';
  return reverse ? '-$rule' : rule;
}

final _separator = RegExp(r'(?:&&|\r?\n)+');
final _header = RegExp(r'@header:\{.+?\}', caseSensitive: false);
final _expression = RegExp(r'\{\{.+?\}\}');
final _offset = RegExp(r'<searchPage([-+]1)>|searchPage([-+]1)');

String? _urls(String? old) {
  if (old == null || old.trim().isEmpty) return null;
  if (old.startsWith('@js:') || old.startsWith('<js>')) return old;
  if (!_separator.hasMatch(old)) return _url(old);
  return old.split(_separator).map((item) => _url(item)?.replaceAll(RegExp(r'\n\s*'), '')).join('\n');
}

String? _url(String? old) {
  if (old == null || old.trim().isEmpty) return null;
  if (old.toLowerCase().startsWith('<js>')) {
    return old.replaceAll('=searchKey', '={{key}}').replaceAll('=searchPage', '={{page}}');
  }
  var url = old;
  final options = <String, String>{};
  final header = _header.firstMatch(url)?[0];
  if (header != null) {
    url = url.replaceAll(header, '');
    options['headers'] = header.substring(8);
  }
  final parts = url.split('|');
  if (parts.length > 1) {
    final charset = parts[1].split('=');
    if (charset.length < 2) throw const FormatException('旧书源字符集格式无效');
    options['charset'] = charset[1];
  }
  url = parts.first.splitMapJoin(_expression,
    onMatch: (m) => m[0]!.replaceAll('searchKey', 'key').replaceAll('searchPage', 'page'),
    onNonMatch: (s) => s.replaceAll('{', '<').replaceAll('}', '>')
        .replaceAll('searchKey', '{{key}}')
        .replaceAllMapped(_offset, (m) => '{{page${m[1] ?? m[2]}}}')
        .replaceAll('searchPage', '{{page}}'),
  );
  final post = url.split('@');
  if (post.length > 1) {
    options['method'] = 'POST';
    options['body'] = post[1];
  }
  return options.isEmpty ? post.first : '${post.first},${_json(options)}';
}
