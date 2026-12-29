import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'source_session.dart';
import 'package:xml/xml.dart' as xml;
import 'package:xml/xpath.dart';

import 'api.dart';

const defaultUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
String sourceUserAgent = defaultUserAgent;

Uri sourceUri(String path, [Uri? base]) {
  final value = path.trim();
  final uri = base == null ? Uri.parse(value) : base.resolve(value);
  if (value.isEmpty || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('只允许 HTTP 或 HTTPS 网页地址');
  }
  return uri;
}

// A chapter can include a Legado request description after the URL.
Uri? chapterUri(Map book, Map chapter) {
  if (book['origin'] == 'loc_book') return null;
  try {
    final String url = chapter['url'] ?? '';
    final base = Uri.tryParse(chapter['baseUrl'] ?? book['tocUrl'] ?? book['bookUrl'] ?? '');
    return sourceUri(url.split(RegExp(r',\s*\{')).first, base);
  } on FormatException {
    return null;
  }
}

Future<Uri?> chapterPayment(Map source, Map book, Map chapter) async {
  final url = chapterUri(book, chapter);
  if (url == null) throw const FormatException('章节地址无效');
  final String script = (_map(source['ruleContent'])['payAction'] ?? '').trim();
  if (script.isEmpty) throw const FormatException('书源未配置购买操作');
  final result = await evaluateSource(source, (input) =>
      _Rules(input, url, book: book, chapter: chapter).run(script, null).toString().trim());
  if (['true', '1'].contains(result.toLowerCase())) return null;
  if (result.contains(RegExp(r',\s*\{'))) throw const FormatException('购买链接无效');
  return sourceUri(result);
}

Map _plan(Map input) {
  final result = sourcePolicy(input);
  if (result['error'] != null) throw FormatException(result['error']);
  return result;
}

Map _map(Object? value) {
  if (value is Map) return value;
  if (value == null || value.toString().trim().isEmpty) return const {};
  return jsonDecode(value as String) as Map;
}

final _put = RegExp(r'@put:(\{[^}]+\})', caseSensitive: false);
final _get = RegExp(r'@get:\{([^}]+)\}', caseSensitive: false);
final _script = RegExp(r'@js:|<js>', caseSensitive: false);

Uri scriptUri(String address, Map source) {
  final root = sourceUri(source['bookSourceUrl'] ?? source['sourceUrl'] ?? '');
  final target = sourceUri(address, root);
  if (target.origin != root.origin || address.contains(RegExp(r',\s*\{'))) {
    throw const FormatException('脚本仅允许同站 HTTP 或 HTTPS GET 请求');
  }
  return target;
}

// Replay a pure rule with bounded responses. The VM has no socket or credential access.
Future<T> evaluateSource<T>(Map source, T Function(Map source) evaluate) async {
  final replies = <String, String>{};
  final metadata = <String, List>{};
  var remaining = 4 << 20;
  final deadline = DateTime.now().add(const Duration(seconds: 45));
  while (true) {
    final input = {...source, #replies: replies, #replyMeta: metadata};
    try {
      return await Isolate.run(() => evaluate(input));
    } on ScriptRequest catch (request) {
      if (replies.length >= 6 || replies.containsKey(request.address) || DateTime.now().isAfter(deadline)) {
        throw const FormatException('脚本请求次数或时间超限');
      }
      final target = scriptUri(request.address, source);
      final reply = await _request(target.toString(), source: source, script: true);
      final response = await _decode(reply.data, reply.charset);
      remaining -= response.length;
      if (remaining < 0) throw const FormatException('脚本响应过大');
      replies[request.address] = response;
      metadata[request.address] = [reply.base.toString(), reply.status, reply.message, reply.contentType];
    }
  }
}

class _Rules {
  _Rules(this.source, this.base, {this.chapter, this.book, this.nextChapter, this.article});
  final Map source;
  final Uri base;
  final Map? chapter, book, article;
  final String? nextChapter;
  final _elapsed = Stopwatch();
  Map<String, String> values = {};

  void put(Map<String, String> changes) {
    values.addAll(changes);
    if (values.length > 128 || jsonEncode(values).length > 65536) {
      throw const FormatException('书源变量超出限制');
    }
  }

  String get(String key) => switch (key) {
    'bookName' when book != null => book!['name'] ?? '',
    'title' when chapter != null => chapter!['title'] ?? '',
    _ => values[key] ?? '',
  };

  dynamic run(String code, dynamic value, {dynamic src, bool url = false, int page = 1, String key = ''}) {
    if (_elapsed.elapsedMilliseconds > 3000) throw const FormatException('本页书源脚本运行超时');
    _elapsed.start();
    try {
      return sourceScript(
        code,
        {
          'source': {
            'variable': source[#variable] ?? '',
            for (final field in ['sourceUrl', 'sourceName', 'bookSourceUrl', 'bookSourceName', 'bookSourceType'])
              if (source[field] != null) field: source[field],
          },
          'ruleValues': values,
          'replyMeta': source[#replyMeta],
          'result': value,
          'src': src,
          'page': page,
          'key': key,
          'baseUrl': base.toString(),
          'rssArticle': article,
          'chapter': chapter,
          'title': chapter?['title'],
          'book': book,
          'nextChapterUrl': nextChapter,
        },
        onPut: put,
        replies: source[#replies] ?? const {},
        library: source['jsLib'] ?? '',
        url: url,
        page: page,
      );
    } finally {
      _elapsed.stop();
    }
  }

  dynamic apply(dynamic row, String rule, {required bool list, String? body}) {
    final original =
        body ??
        switch (row) {
          Element node => node.outerHtml,
          Document document => document.outerHtml,
          _ => row,
        };
    dynamic result = original;
    final parts = scriptParts(rule);
    for (var i = 0; i < parts.length; i += 3) {
      final code = rule.substring(parts[i + 1], parts[i + 2]);
      if (parts[i] == 1) {
        result = run(code, result, src: original);
      } else {
        final input = i == 0
            ? row
            : result is String
            ? _document(result)
            : result;
        result = list
            ? [for (final item in _select(input, code)) item is Element ? item.outerHtml : item]
            : _plainField(input, code);
      }
    }
    return result;
  }
}

String sourceUrlRule(String template, Map source, String keyword, int page) {
  if (!template.contains('{{') && !template.contains('<') && !_script.hasMatch(template)) return template;
  final base = Uri.parse(source['bookSourceUrl'] ?? source['sourceUrl'] ?? '');
  return _Rules(source, base).run(template, null, url: true, key: keyword, page: page);
}

void checkSourceLogin(Map source, Uri base, String body, int status, String message, String? contentType) {
  final String check = source['loginCheckJs'] ?? '';
  if (check.trim().isEmpty) return;
  // Keep headers, cookies and account data outside the rule VM.
  const response = r'''
    globalThis.result = ((data) => Object.freeze({
      body: () => data.body,
      url: () => baseUrl,
      code: () => data.status,
      message: () => data.message,
      isSuccessful: () => data.status >= 200 && data.status < 300,
      headers: () => ({get: name => String(name).toLowerCase() === 'content-type' ? data.contentType : null}),
      toJSON: () => true,
    }))(result);
  ''';
  try {
    final allowed = sourceScript(
      check,
      {
        'baseUrl': base.toString(),
        'source': {
          for (final key in ['bookSourceUrl', 'bookSourceName', 'sourceUrl', 'sourceName'])
            if (source[key] != null) key: source[key],
          'variable': source[#variable] ?? '',
        },
        'result': {'body': body, 'status': status, 'message': message, 'contentType': contentType},
      },
      library: '$response\n${source['jsLib'] ?? ''}',
    );
    if (allowed != true) throw const FormatException('来源未确认登录状态，请检查登录信息');
  } on ScriptRequest {
    throw const FormatException('登录检查需要额外请求，请先在来源中登录');
  } on FormatException {
    throw const FormatException('登录检查未通过，请检查来源登录状态或登录规则');
  }
}

Future<(Uri, String)> sourceDocument(
  String path, {
  Map source = const {},
  int page = 1,
  String key = '',
  bool template = false,
}) async {
  // Only imported source rules are programs. Follow-up links and media URLs are always data.
  final target = template ? await evaluateSource(source, (input) => sourceUrlRule(path, input, key, page)) : path;
  final reply = await _request(target, source: source, optionsAllowed: template);
  final body = await _decode(reply.data, reply.charset);
  if ((source['loginCheckJs'] as String?)?.trim().isNotEmpty == true) {
    final (:base, :status, :message, :contentType, data: _, charset: _) = reply;
    await Isolate.run(() => checkSourceLogin(source, base, body, status, message, contentType));
  }
  return (reply.base, body);
}

String speechRequest(Map engine, String text, int rate) {
  final String request = sourceScript(
    engine['url'],
    {
      'speakText': text,
      'speakSpeed': rate,
      'source': {'name': engine['name']},
    },
    url: true,
    library: engine['jsLib'] ?? '',
  );
  if (!request.startsWith('https://')) throw const FormatException('在线朗读地址必须使用 HTTPS');
  return request;
}

Future<Uint8List> onlineSpeech(Map engine, String text, int rate, void Function(void Function()) cancel) async {
  final url = await Isolate.run(() => speechRequest(engine, text, rate));
  final data = (await _request(url, source: engine, optionsAllowed: true, cancel: cancel, speech: true)).data;
  if (data.isEmpty) throw const FormatException('未收到语音数据');
  return data;
}

Future<Uint8List> sourceImage(
  String path,
  Map source, {
  void Function(int percent)? progress,
  void Function(void Function())? cancel,
}) async {
  final bytes = (await _request(path, source: source, progress: progress, cancel: cancel)).data;
  return bytes;
}

Future<void> downloadMedia(
  String url,
  Map source,
  File output,
  bool audio,
  void Function(void Function()) cancel,
) async {
  await _request(url, source: source, output: output, audio: audio, cancel: cancel);
}

typedef _Response = ({Uri base, Uint8List data, String charset, int status, String message, String? contentType});

String loginPost(Map source, String address) {
  const invalid = FormatException('只允许向当前 HTTPS 来源提交登录表单');
  try {
    if (address.length > 4096) throw invalid;
    final split = address.indexOf(RegExp(r',\s*\{'));
    if (split <= 0) throw invalid;
    final target = scriptUri(address.substring(0, split), source);
    if (target.scheme != 'https' || target.hasFragment || target.hasQuery) throw invalid;
    final options = _map(address.substring(split + 1));
    final body = options['body'];
    if (options['method']?.toString().toUpperCase() != 'POST' || (body is! String && body is! Map)) throw invalid;
    final headers = _map(options['headers']);
    final type = headers['Content-Type'] ?? headers['content-type'] ??
        (body is Map ? 'application/json' : 'application/x-www-form-urlencoded');
    if (headers.length > 1 || headers.keys.any((k) => k.toLowerCase() != 'content-type') ||
        !['application/json', 'application/x-www-form-urlencoded'].contains(type)) {
      throw invalid;
    }
    return '$target,${jsonEncode({'method': 'POST', 'body': body, 'headers': {'Content-Type': type}})}';
  } catch (_) {
    throw invalid;
  }
}

Future<Uint8List> verificationImage(Map source, String path) async {
  final url = scriptUri(path, source);
  final response = await _request(url.toString(), source: const {}, script: true, login: true);
  if (response.data.isEmpty || response.data.length > 1 << 20 ||
      response.contentType?.toLowerCase().startsWith('image/') != true) {
    throw const FormatException('未收到验证码图片');
  }
  return response.data;
}

Future<String> submitLogin(Map source, String address) async {
  final request = loginPost(source, address);
  final response = await _request(request, source: const {}, optionsAllowed: true, login: true);
  return _decode(response.data, response.charset);
}

Future<_Response> _request(
  String path, {
  required Map source,
  File? output,
  bool audio = false,
  bool script = false,
  bool speech = false,
  bool login = false,
  bool optionsAllowed = false,
  void Function(int percent)? progress,
  void Function(void Function())? cancel,
}) async {
  final parts = optionsAllowed ? path.indexOf(RegExp(r',\s*\{')) : -1;
  final address = parts == -1 ? path : path.substring(0, parts);
  final options = parts == -1 ? const {} : _map(path.substring(parts + 1));
  final String? base = source['bookSourceUrl'] ?? source['sourceUrl'];
  final url = sourceUri(address, base == null ? null : Uri.tryParse(base));
  final kind = script
      ? 'script'
      : speech
      ? 'speech'
      : audio
      ? 'audio'
      : 'document';
  final plan = _plan({
    'action': 'request',
    'kind': kind,
    'method': (options['method'] ?? 'GET').toString(),
    'headers': [
      ['User-Agent', sourceUserAgent],
      for (final headers in [_map(source['header']), _map(options['headers'])])
        for (final entry in headers.entries) [entry.key.toString(), entry.value.toString()],
    ],
  });
  final int limit = plan['limit'];
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  client.findProxy = (_) => 'DIRECT';
  var closed = false, release = false;
  final rateKey = base ?? url.origin;
  final rate = (source['concurrentRate'] ?? '').toString().trim();
  Completer<void>? waiting;
  void close() {
    if (closed) return;
    closed = true;
    final pending = waiting;
    if (pending != null && !pending.isCompleted) pending.complete();
    client.close(force: true);
  }

  Future<_Response> fetch() async {
    if (rate.isNotEmpty && rate != '0') {
      while (!closed) {
        final slot = _plan({'action': 'rate', 'key': rateKey, 'rule': rate});
        final int delay = slot['delay'];
        if (delay == 0) {
          release = slot['release'];
          break;
        }
        final pending = waiting = Completer<void>();
        final timer = Timer(Duration(milliseconds: delay), pending.complete);
        await pending.future;
        timer.cancel();
        waiting = null;
      }
    }
    if (closed) throw const HttpException('请求已取消');
    var target = url;
    String method = plan['method'];
    for (var count = 0; count < plan['maxRequests']; count++) {
      final request = await client.openUrl(method, target);
      request.followRedirects = false;
      for (final entry in (plan['headers'] as Map).entries) {
        request.headers.set(entry.key, entry.value);
      }
      if (plan['session'] && target.origin == url.origin) {
        final cookie = await sourceCookie(source, target);
        if (cookie != null) request.headers.set(HttpHeaders.cookieHeader, cookie);
      }
      if (method == 'POST') {
        final body = options['body'] ?? '';
        request.headers.contentType ??= ContentType('application', 'x-www-form-urlencoded');
        request.add(utf8.encode(body is String ? body : jsonEncode(body)));
      }
      final response = await request.close();
      // HttpClientResponse.isRedirect only recognizes 303 after a POST.
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        if (login) throw const FormatException('登录表单不允许重定向');
        final next = sourceUri(response.headers.value('location') ?? '', target);
        method = _plan({
          'action': 'redirect',
          'kind': kind,
          'method': method,
          'status': response.statusCode,
          'origin': target.origin,
          'target': next.origin,
          'authenticated': request.headers.value(HttpHeaders.cookieHeader) != null,
        })['method'];
        target = next;
        await response.drain<void>();
        continue;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: target);
      }
      _Response reply(Uint8List bytes, String charset) => (
        base: target,
        data: bytes,
        charset: charset,
        status: response.statusCode,
        message: response.reasonPhrase,
        contentType: response.headers.contentType?.toString(),
      );
      if (output != null) {
        final type = response.headers.contentType?.mimeType ?? '';
        if (type.startsWith('text/') || type == 'application/json') throw const FormatException('未收到媒体文件');
        final file = await output.open(mode: FileMode.write);
        var size = 0;
        try {
          await for (final chunk in response.timeout(const Duration(seconds: 35))) {
            size += chunk.length;
            if (size > limit) throw const FormatException('媒体文件过大');
            await file.writeFrom(chunk);
          }
          if (size == 0) throw const FormatException('媒体文件为空');
        } finally {
          await file.close();
        }
        return reply(Uint8List(0), '');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > limit) throw const FormatException('响应过大');
        bytes.add(chunk);
        if (response.contentLength > 0) {
          progress?.call((bytes.length * 100 ~/ response.contentLength).clamp(0, 100));
        }
      }
      final charset = options['charset'] ?? response.headers.contentType?.charset ?? '';
      final data = bytes.takeBytes();
      return reply(data, charset as String);
    }
    throw const FormatException('重定向过多');
  }

  try {
    cancel?.call(close);
    return await fetch().timeout(Duration(seconds: plan['timeout']));
  } finally {
    close();
    if (release) _plan({'action': 'rate', 'key': rateKey});
  }
}

Future<String> _decode(Uint8List data, String charset) => Isolate.run(() {
  if (charset.isEmpty || charset.toLowerCase().replaceAll('-', '') == 'utf8') {
    try {
      return utf8.decode(data);
    } on FormatException {
      if (charset.isNotEmpty) rethrow;
    }
  }
  return decodeSource(charset, data);
});

Map<String, String> sourceCategories(Map source, bool rss) {
  String value = (source[rss ? 'sortUrl' : 'exploreUrl'] ?? '').trim();
  if (value.toLowerCase().startsWith('@js:') || value.toLowerCase().startsWith('<js>')) {
    final base = Uri.parse(source[rss ? 'sourceUrl' : 'bookSourceUrl']);
    final items = _Rules(source, base).apply('', value, list: false);
    value = items is String ? items : jsonEncode(items);
  }
  if (value.isEmpty) return {};
  if (value.startsWith('[')) {
    return {
      for (final row in jsonDecode(value) as List)
        if (row['url'] != null && row['title'] != null) row['title']: row['url'],
    };
  }
  final categories = <String, String>{};
  for (final item in value.split(RegExp(r'&&|\r?\n'))) {
    final split = item.indexOf('::');
    if (split > 0) categories[item.substring(0, split).trim()] = item.substring(split + 2).trim();
  }
  return categories;
}

Iterable<dynamic> _descendants(dynamic root) sync* {
  final stack = [root];
  while (stack.isNotEmpty) {
    final item = stack.removeLast();
    yield item;
    if (item is List) stack.addAll(item.reversed);
    if (item is Map) stack.addAll(item.values.toList().reversed);
  }
}

List<dynamic> _jsonPath(dynamic root, String rule) {
  var values = [root];
  var path = rule.replaceFirst(RegExp(r'^\$'), '');
  final step = RegExp(r'''^(?:\.?([\w\-*\u0080-\uffff]+)|\[((?:[^\]'"]|'[^']*'|"[^"]*")*)\])''');
  while (path.isNotEmpty) {
    final deep = path.startsWith('..');
    if (deep) path = path.substring(2);
    final match = step.matchAsPrefix(path);
    if (match == null) throw FormatException('无法解析 JSON 路径 $rule');
    final token = match[1] ?? match[2]!;
    final filter = RegExp(r'''^\?\(@\.([\w.-]+)(?:\s*(==|!=|<=|>=|<|>)\s*(.+))?\)$''').firstMatch(token);
    final next = [];
    for (final value in deep ? values.expand(_descendants) : values) {
      if (filter != null && value is List) {
        final raw = filter[3]?.trim();
        final expected = raw == null
            ? null
            : raw.startsWith("'") && raw.endsWith("'")
            ? raw.substring(1, raw.length - 1)
            : jsonDecode(raw);
        for (final item in value) {
          final result = _jsonPath(item, filter[1]!);
          final actual = result.firstOrNull;
          if (switch (filter[2]) {
            '==' => actual == expected,
            '!=' => actual != expected,
            '>' => actual is num && expected is num && actual > expected,
            '>=' => actual is num && expected is num && actual >= expected,
            '<' => actual is num && expected is num && actual < expected,
            '<=' => actual is num && expected is num && actual <= expected,
            _ => result.isNotEmpty,
          }) {
            next.add(item);
            if (next.length > 100000) throw const FormatException('规则结果过多');
          }
        }
        continue;
      }
      for (final part in RegExp(r'''(?:[^,'"]|'[^']*'|"[^"]*")+''').allMatches(token)) {
        final key = part[0]!.trim();
        final quoted = key.length >= 2 && (key.startsWith('"') || key.startsWith("'"));
        final field = quoted ? key.substring(1, key.length - 1) : key;
        if (key == '*') {
          if (value is List) next.addAll(value);
          if (value is Map) next.addAll(value.values);
        } else if (value is Map && value.containsKey(field)) {
          next.add(value[field]);
        } else if (value is List) {
          final length = value.length;
          if (key.contains(':')) {
            final parts = key.split(':');
            final stride = parts.length == 3 ? int.parse(parts[2]) : 1;
            if (stride == 0 || stride < -0x7fffffff || stride > 0x7fffffff || parts.length > 3) {
              throw const FormatException('无效的数组切片');
            }
            int bound(String s, int fallback) {
              if (s.isEmpty) return fallback;
              final n = int.parse(s);
              return (n < 0 ? n + length : n).clamp(stride > 0 ? 0 : -1, stride > 0 ? length : length - 1);
            }

            final start = bound(parts.first, stride > 0 ? 0 : length - 1);
            final end = bound(parts[1], stride > 0 ? length : -1);
            for (var i = start; stride > 0 ? i < end : i > end; i += stride) {
              next.add(value[i]);
            }
          } else {
            var at = int.tryParse(field);
            if (at != null) {
              if (at < 0) at += length;
              if (at >= 0 && at < length) next.add(value[at]);
            }
          }
        }
      }
      if (next.length > 100000) throw const FormatException('规则结果过多');
    }
    path = path.substring(match.end);
    values = next;
  }
  return values;
}

final _xpathPrefix = RegExp(r'^@xpath:', caseSensitive: false);
bool _xpathRule(String path) => path.startsWith(_xpathPrefix) || path.startsWith('/') || path.startsWith('./');

List<dynamic> _xpath(Node root, String path) {
  final elements = <xml.XmlNode, Element>{};
  xml.XmlElement convert(Element node) {
    final element = xml.XmlElement(
      xml.XmlName.parts(node.localName!),
      [
        for (final attr in node.attributes.entries)
          xml.XmlAttribute(xml.XmlName.parts(attr.key.toString()), attr.value),
      ],
      [
        for (final child in node.nodes)
          if (child is Element) convert(child) else if (child is Text) xml.XmlText(child.data),
      ],
    );
    elements[element] = node;
    return element;
  }

  final xml.XmlNode context;
  if (root is Document) {
    context = xml.XmlDocument([convert(root.documentElement!)]);
  } else {
    context = convert(root as Element);
    if (path.startsWith('/')) path = '.$path';
  }
  return [
    for (final item in context.xpathEvaluate(path).take(100000))
      if (item is XPathNode && item.node is xml.XmlElement) elements[item.node]! else item.stringValue,
  ];
}

List<dynamic> _branches(String rule, List<dynamic> Function(String) read) {
  if (!rule.contains('&&') && !rule.contains('||') && !rule.contains('%%')) return read(rule);
  final parts = ruleParts(rule, 3);
  if (parts.length <= 2) return read(rule);
  final lists = <List<dynamic>>[];
  for (final part in parts.skip(1)) {
    final rows = read(part.trim());
    if (parts.first == '||' && rows.isNotEmpty) return rows;
    lists.add(rows);
  }
  if (parts.first != '%%') return lists.expand((items) => items).toList();
  final result = [];
  for (var i = 0; ; i++) {
    final size = result.length;
    for (final items in lists) {
      if (i < items.length) result.add(items[i]);
    }
    if (result.length == size) return result;
  }
}

List<dynamic> _select(dynamic root, String path) => _branches(path, (part) => _selectOne(root, part));

List<dynamic> _selectOne(dynamic root, String path) {
  path = path.trim().replaceFirst(RegExp(r'^@(css|json):', caseSensitive: false), '');
  if (path.isEmpty) return [root];
  if (root is! Element && root is! Document) return _jsonPath(root, path);
  if (_xpathRule(path)) return _xpath(root, path.replaceFirst(_xpathPrefix, ''));
  var rows = [root];
  for (var selector in path.contains('@') ? ruleParts(path, 1).skip(1) : [path]) {
    if (selector.isEmpty) continue;
    final index = RegExp(r'\.(-?\d+)$').firstMatch(selector);
    if (index != null) selector = selector.substring(0, index.start);
    selector = selector
        .replaceFirst(RegExp(r'^class\.'), '.')
        .replaceFirst(RegExp(r'^id\.'), '#')
        .replaceFirst(RegExp(r'^tag\.'), '');
    final next = <Element>[];
    for (final node in rows) {
      final matches = selector == 'children'
          ? node.children as List<Element>
          : node.querySelectorAll(selector) as List<Element>;
      if (index == null) {
        next.addAll(matches);
      } else {
        var at = int.parse(index[1]!);
        if (at < 0) at += matches.length;
        if (at >= 0 && at < matches.length) next.add(matches[at]);
      }
    }
    rows = next;
  }
  return rows;
}

String articleBody(Map? article) {
  for (final key in ['content', 'description']) {
    if (article?[key] case final String value when value.trim().isNotEmpty) return value;
  }
  return '';
}

List<String> articleSpeech(String body) => utterances(_text(html.parse(body).body!));

String _text(Element node, {String Function(Element)? image}) {
  final buffer = StringBuffer();
  void visit(Node child) {
    if (child is Text) buffer.write(child.data);
    if (child is! Element || ['script', 'style', 'noscript'].contains(child.localName)) return;
    if (child.localName == 'br') buffer.writeln();
    if (child.localName == 'img' && image != null) buffer.write(image(child));
    for (final inner in child.nodes) {
      visit(inner);
    }
    if (['p', 'div', 'li', 'h1', 'h2', 'h3'].contains(child.localName)) buffer.writeln();
  }

  visit(node);
  return buffer.toString().trim();
}

String sourceField(dynamic row, String? expression) => _value(row, expression, _Rules(const {}, Uri()));

String _value(dynamic row, String? expression, _Rules context) {
  if (expression == null || expression.isEmpty) return '';
  if (_put.hasMatch(expression)) {
    expression = expression.replaceAllMapped(_put, (match) {
      final rules = Map<String, String>.from(jsonDecode(match[1]!));
      for (final entry in rules.entries) {
        context.put({entry.key: _value(row, entry.value, context)});
      }
      return '';
    });
    if (expression.isEmpty) return '';
  }
  if (_script.hasMatch(expression)) {
    final result = context.apply(row, expression, list: false);
    if (result == null) return '';
    return result is List ? result.join('\n') : result.toString();
  }
  if (expression.contains('{{') || _get.hasMatch(expression)) {
    // Substitute saved text only after identifying code, so values never become scripts.
    final start = expression.indexOf('##', expression.lastIndexOf('}}') + 1);
    final template = start < 0 ? expression : expression.substring(0, start);
    final expanded = template.replaceAllMapped(RegExp(r'@get:\{([^}]+)\}|\{\{(.*?)\}\}', dotAll: true, caseSensitive: false), (m) {
      if (m[1] != null) return context.get(m[1]!);
      final text = m[2]!.trim();
      if (text.startsWith('@') || text.startsWith(r'$.')) return _plainField(row, text);
      final raw = row is Element
          ? row.outerHtml
          : row is Document
          ? row.outerHtml
          : row;
      return context.run(text, raw)?.toString() ?? '';
    });
    return start < 0 ? expanded : _replaceField(expanded, expression.substring(start).split('##'));
  }
  return _plainField(row, expression);
}

String _plainField(dynamic row, String? expression) {
  if (expression == null || expression.isEmpty) return '';
  final sections = expression.split('##');
  final results = _branches(sections.first, (path) {
    final dom = row is Element || row is Document;
    var field = 'text';
    if (dom && !_xpathRule(path)) {
      path = path.replaceFirst(RegExp(r'^@css:', caseSensitive: false), '');
      final parts = path.contains('@') ? ruleParts(path, 1) : const <String>[];
      final i = parts.length > 2 ? path.length - parts.last.length - 1 : -1;
      if (i >= 0 || ['text', 'textNodes', 'ownText', 'html', 'all', 'href', 'src', 'title'].contains(path)) {
        field = path.substring(i + 1);
        path = i == -1 ? '' : path.substring(0, i);
      }
    }
    final values = <String>[];
    for (final item in _selectOne(row, path)) {
      if (item == null) continue;
      if (item is! Element) {
        values.add(item is Document ? _text(item.body!) : item.toString());
        continue;
      }
      values.add(switch (field) {
        'text' => _text(item),
        'textNodes' || 'ownText' => item.nodes.whereType<Text>().map((n) => n.data.trim()).join('\n'),
        'html' => item.innerHtml,
        'all' => item.outerHtml,
        _ => item.attributes[field] ?? '',
      });
    }
    final value = _replaceField(values.join('\n').trim(), sections);
    return value.trim().isEmpty ? [] : value.trim().split('\n');
  });
  return results.join('\n');
}

String _replaceField(String value, List<String> sections) {
  if (sections.length > 1 && sections[1].isNotEmpty) {
    final replacement = sections.length > 2 ? sections[2] : '';
    value = value.replaceAllMapped(
      RegExp(sections[1]),
      (match) => replacement.replaceAllMapped(RegExp(r'\$(\d+)'), (id) => match.group(int.parse(id[1]!)) ?? ''),
    );
  }
  return value;
}

dynamic _document(String body) {
  final value = body.trimLeft();
  return value.startsWith('{') || value.startsWith('[') ? jsonDecode(value) : html.parse(body);
}

List<Map> sourceRows(
  String body,
  Uri base,
  Map rules,
  String list,
  Map<String, String> fields, {
  Map source = const {},
  Map? book,
}) {
  return _sourceRows(body, _document(body), _Rules(source, base, book: book), rules, list, fields);
}

List<Map> _sourceRows(
  String body,
  dynamic root,
  _Rules context,
  Map rules,
  String list,
  Map<String, String> fields,
) {
  final String expression = rules[list] ?? '';
  if (expression.isEmpty) throw FormatException('未设置 $list 规则');
  final path = expression.replaceFirst(RegExp(r'^[-+]'), '');
  final List rows = _script.hasMatch(path)
      ? context.apply(root, path, list: true, body: body)
      : _select(root, path);
  final shared = context.values;
  final results = <Map>[];
  for (final row in expression.startsWith('-') ? rows.reversed : rows) {
    context.values = {...shared};
    results.add(<String, dynamic>{
      for (final entry in fields.entries)
        entry.key: _field(row, rules[entry.value], context.base, entry.key, context),
    });
  }
  context.values = shared;
  return results;
}

String _field(dynamic row, String? rule, Uri base, String key, [_Rules? scope]) {
  final value = _value(row, rule, scope ?? _Rules(const {}, base));
  if (key == 'author') return bookAuthor(value);
  if (key == 'intro' && value.contains('<')) return _text(html.parse(value).body!);
  if (value.isEmpty || !{'bookUrl', 'coverUrl', 'tocUrl', 'url', 'link', 'image'}.contains(key)) return value;
  return sourceUri(value, base).toString();
}

Future<bool> canLoadCover(bool onlyWifi) async =>
    !onlyWifi || (await Connectivity().checkConnectivity()).contains(ConnectivityResult.wifi);

Future<String> lookupCover(String url, String rule, String name) async {
  final (base, body) = await sourceDocument(url, key: name, template: true);
  return Isolate.run(() => _field(_document(body), rule, base, 'coverUrl'));
}

Future<String> dictionaryLookup(Map rule, String word) async {
  final (base, body) = await sourceDocument(rule['urlRule'], key: word, template: true);
  return Isolate.run(() {
    final value = _value(_document(body), rule['showRule'], _Rules(const {}, base));
    return value.contains('<') ? _text(html.parse(value).body!) : value;
  });
}

Future<List<Map>> onlineResults(
  Map source,
  String path, {
  String key = '',
  int page = 1,
  bool explore = false,
}) async {
  final (base, body) = await sourceDocument(path, source: source, key: key, page: page, template: true);
  final rules = _map(source[explore ? 'ruleExplore' : 'ruleSearch']);
  return evaluateSource(source, (source) {
    final rows = sourceRows(body, base, rules, 'bookList', const {
      'name': 'name',
      'author': 'author',
      'bookUrl': 'bookUrl',
      'coverUrl': 'coverUrl',
      'intro': 'intro',
      'latestChapterTitle': 'lastChapter',
      'wordCount': 'wordCount',
      'kind': 'kind',
    }, source: source);
    return [
      for (final row in rows)
        if (row['name'].isNotEmpty && row['bookUrl'].isNotEmpty)
          {...row, 'origin': source['bookSourceUrl'], 'originName': source['bookSourceName']},
    ];
  });
}

Future<Map> onlineDetails(Map source, Map book) async {
  final rules = _map(source['ruleBookInfo']);
  final (base, body) = await sourceDocument(book['bookUrl'], source: source);
  return evaluateSource(source, (source) {
    final root = _document(body);
    final row = _select(root, rules['init'] ?? '').firstOrNull ?? root;
    final result = {...book};
    final scope = _Rules(source, base, book: book);
    for (final key in ['name', 'author', 'intro', 'coverUrl', 'tocUrl', 'kind', 'wordCount', 'latestChapterTitle']) {
      final value = _field(row, rules[key == 'latestChapterTitle' ? 'lastChapter' : key], base, key, scope);
      if (value.isNotEmpty) result[key] = value;
    }
    if ((result['tocUrl'] ?? '').isEmpty) result['tocUrl'] = base.toString();
    return result;
  });
}

// A next-page rule can yield a single chain or an ordered index of pages.
// Only follow links from the index itself. Subsequent URLs are data, never templates.
Future<List<T>> _readPages<T>(
  Map source,
  String first,
  String? nextRule,
  List<T> Function(String, dynamic, _Rules) extract, {
  Map? book,
  Map? chapter,
  String? nextChapter,
}) async {
  final error = chapter == null ? '目录翻页重复或过多' : '正文翻页重复或过多';
  final result = <T>[];
  final pages = [first];
  final seen = <String>{};
  final resolved = <String>[];
  var indexed = false;
  for (var i = 0; i < pages.length; i++) {
    final path = pages[i];
    if (path == nextChapter) break;
    if (!seen.add(path)) throw FormatException(error);
    final (base, body) = await sourceDocument(path, source: source);
    if (base.toString() == nextChapter) break;
    if (base.toString() != path && !seen.add(base.toString())) throw FormatException(error);
    resolved.add(base.toString());
    final follow = !indexed && nextRule != null && nextRule.isNotEmpty;
    final (items, links) = await evaluateSource(source, (input) {
      final context = _Rules(input, base, book: book, chapter: chapter, nextChapter: nextChapter);
      final root = _document(body);
      final items = extract(body, root, context);
      final next = <String>{};
      if (follow) {
        for (final line in const LineSplitter().convert(_value(root, nextRule, context))) {
          if (line.trim().isEmpty) continue;
          final url = sourceUri(line, base);
          if (url == base) continue;
          next.add(url.toString());
        }
      }
      return (items, next);
    });
    result.addAll(items);
    if (links.isNotEmpty) {
      final plan = _plan({
        'action': 'pages',
        'kind': chapter == null ? 'directory' : 'chapter',
        'seen': resolved,
        'links': links.toList(),
        'nextChapter': ?nextChapter,
      });
      indexed = plan['fanOut'];
      pages.addAll((plan['links'] as List).cast<String>());
    }
  }
  return result;
}

Future<List<Map>> onlineDirectory(Map source, Map book) async {
  final rules = _map(source['ruleToc']);
  final String list = rules['chapterList'] ?? '';
  final reverse = list.startsWith('-');
  final fields = {...rules, 'chapterList': reverse ? list.substring(1) : list};
  final chapters = await _readPages<Map>(source, book['tocUrl'], rules['nextTocUrl'], (body, root, context) {
    final rows = _sourceRows(body, root, context, fields, 'chapterList', const {
      'title': 'chapterName',
      'url': 'chapterUrl',
      'volume': 'isVolume',
      'vip': 'isVip',
      'pay': 'isPay',
    });
    for (final (index, item) in rows.indexed) {
      for (final flag in ['volume', 'vip', 'pay']) {
        item[flag] = !['', '0', 'false'].contains(item[flag]);
      }
      if (item['url'].isEmpty) {
        item['url'] = item['volume']
            ? context.base.replace(fragment: 'volume-$index').toString()
            : context.base.toString();
      }
    }
    return rows.where((item) => item['title'].isNotEmpty).toList();
  }, book: book);
  if (chapters.isEmpty) throw const FormatException('未找到章节');
  // Match the original directory's last-occurrence ordering across page boundaries.
  final seen = <String>{};
  return (reverse ? chapters : chapters.reversed)
      .where((item) => seen.add(item['url']))
      .toList()
      .reversed
      .toList();
}

List<String> mediaLinks(String value, Uri base, bool audio) {
  final tags = html.parseFragment(value).querySelectorAll(audio ? 'audio[src],source[src]' : 'img');
  final raw = tags.isEmpty
      ? const LineSplitter().convert(value)
      : tags.map((e) => e.attributes['data-src'] ?? e.attributes['src'] ?? '');
  return [
    for (final item in raw)
      if (item.trim().isNotEmpty) sourceUri(item, base).toString(),
  ];
}

Future<List<String>> onlineMedia(Map source, Map chapter, {required bool audio, String? nextChapter, Map? book}) async {
  final rules = _map(source['ruleContent']);
  final String url = chapter['url'];
  if (chapter['isVolume'] == 1 || chapter['volume'] == true) return [];
  if ((rules['content'] ?? '').isEmpty) return [sourceUri(url).toString()];
  final links = await _readPages<String>(
    source,
    url,
    rules['nextContentUrl'],
    (_, root, context) {
      final value = _value(root, rules['content'], context);
      return mediaLinks(value, context.base, audio);
    },
    book: book,
    chapter: chapter,
    nextChapter: nextChapter,
  );
  if (links.isEmpty) throw FormatException(audio ? '没有可播放的音频' : '没有可阅读的图片');
  return links;
}

Future<String> onlineChapter(Map source, Map chapter, String? nextChapter, {Map? book}) async =>
    (await onlineChapterPage(source, chapter, nextChapter, book: book)).text;

Future<ChapterContent> onlineChapterPage(Map source, Map chapter, String? nextChapter, {Map? book}) async {
  final rules = _map(source['ruleContent']);
  final pages = await _readPages<(String, List<String>)>(
    source,
    chapter['url'],
    rules['nextContentUrl'],
    (_, root, context) {
      final value = _value(root, rules['content'], context);
      final images = <String>[];
      final plain = value.contains(RegExp(r'<(?:p|br|div|img)\b', caseSensitive: false))
          ? _text(html.parse(value).body!, image: (tag) {
              final path = tag.attributes['data-src'] ?? tag.attributes['src'] ?? '';
              try {
                final url = sourceUri(path, context.base).toString();
                if (url.length <= 8192 && images.length < 2048) {
                  images.add(url);
                  return '\ufffc';
                }
              } on FormatException {
                // A broken illustration must not discard the rest of the chapter.
              }
              return tag.attributes['alt'] ?? '';
            })
          : value;
      if (plain.isEmpty) throw const FormatException('未找到正文');
      return [(plain, images)];
    },
    book: book,
    chapter: chapter,
    nextChapter: nextChapter,
  );
  if (pages.isEmpty) throw const FormatException('未找到正文');
  final text = pages.map((part) => part.$1).join('\n');
  final String replace = rules['replaceRegex'] ?? '';
  final filtered = replace.isEmpty ? text : await evaluateSource(source, (input) {
    final context = _Rules(input, sourceUri(chapter['url']), book: book, chapter: chapter, nextChapter: nextChapter);
    return _value(text, replace, context);
  });
  if (filtered.trim().isEmpty) throw const FormatException('未找到正文');
  final images = [for (final part in pages) ...part.$2];
  if (images.isEmpty) return ChapterContent(filtered);
  if (images.length > 2048) throw const FormatException('章节插图过多');
  final anchors = <int>[];
  final plain = filtered.replaceAllMapped('\ufffc', (match) {
    anchors.add(match.start - anchors.length);
    return '';
  });
  if (anchors.length != images.length) {
    if (plain.trim().isEmpty) throw const FormatException('未找到正文');
    return ChapterContent(plain);
  }
  return ChapterContent(plain, images, anchors);
}

Future<String> articleText(Map source, Map article) async {
  final (base, body) = await sourceDocument(article['link'], source: source);
  return evaluateSource(
    source,
    (input) => _value(_document(body), input['ruleContent'], _Rules(input, base, article: article)),
  );
}

Future<List<Map>> subscribe(Map source, String category, String path) async =>
    (await subscriptionPage(source, category, path)).items;

Future<({List<Map> items, String? next, String url})> subscriptionPage(
  Map source,
  String category,
  String path, {
  List<String> previous = const [],
}) async {
  final String rule = (source['ruleNextPage'] ?? '').trim();
  final numbered = rule.toUpperCase() == 'PAGE';
  // PAGE reuses the imported template. Links extracted from documents are always data.
  final page = previous.length + 1;
  final (base, body) = await sourceDocument(
    path,
    source: source,
    template: previous.isEmpty || numbered,
    page: page,
  );
  // A POST source can send its page number in the body and keep the same URL.
  final current = numbered ? base.replace(fragment: 'page=$page').toString() : base.toString();
  return evaluateSource(source, (source) {
    final context = _Rules(source, base);
    final custom = (source['ruleArticles'] ?? '').isNotEmpty;
    final root = custom || (rule.isNotEmpty && !numbered) ? _document(body) : null;
    final rows = !custom
        ? parseFeed(body)
        : _sourceRows(body, root, context, source, 'ruleArticles', const {
            'title': 'ruleTitle',
            'pubDate': 'rulePubDate',
            'description': 'ruleDescription',
            'image': 'ruleImage',
            'link': 'ruleLink',
          });
    final items = <Map>[
      for (final row in rows)
        if ((row['link'] ?? '').isNotEmpty && (row['title'] ?? '').trim().isNotEmpty)
          {
            ...row,
            'link': sourceUri(row['link'], base).toString(),
            if ((row['image'] ?? '').isNotEmpty) 'image': sourceUri(row['image'], base).toString(),
            'group': source['sourceGroup'] ?? '',
            'origin': source['sourceUrl'],
            'sort': category,
            'read': false,
          },
    ];
    String? next;
    if (rule.isNotEmpty && items.isNotEmpty) {
      final plan = _plan({
        'action': 'pages',
        'kind': 'feed',
        'seen': [...previous, current],
        'links': [
          if (numbered)
            path
          else
            for (final link in const LineSplitter().convert(_value(root, rule, context)))
              if (link.trim().isNotEmpty) sourceUri(link, base).toString(),
        ],
      });
      next = (plan['links'] as List).firstOrNull;
    }
    return (items: items, next: next, url: current);
  });
}

String debugKeyword(Map source) {
  try {
    final value = _map(source['ruleSearch'])['checkKeyWord'];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  } on FormatException {
    return '我的';
  }
  return '我的';
}

Future<void> checkSource(Map source, bool rss, Map options, bool Function() active) async {
  if (rss) {
    final String url = source['sourceUrl'];
    if (source['singleUrl'] == 1) {
      await sourceDocument(url, source: source);
    } else if ((await subscribe(source, '', url)).isEmpty) {
      throw const FormatException('没有文章');
    }
    return;
  }
  Map? book;
  if (options['search'] == true) {
    final String url = source['searchUrl'] ?? '';
    if (url.isEmpty) throw const FormatException('缺少搜索地址');
    final hits = await onlineResults(source, url, key: debugKeyword(source));
    if (hits.isEmpty) throw const FormatException('没有搜索结果');
    book = hits.first;
  }
  if (options['discover'] == true && active()) {
    final categories = await evaluateSource(source, (input) => sourceCategories(input, false));
    final String path = categories.values.where((v) => v.isNotEmpty).firstOrNull ?? source['exploreUrl'] ?? '';
    if (path.isEmpty) throw const FormatException('缺少发现地址');
    if (!active()) return;
    final rows = await onlineResults(source, path, explore: true);
    if (rows.isEmpty) throw const FormatException('没有发现结果');
    book ??= rows.first;
  }
  if (options['info'] != true || book == null || !active()) return;
  final details = await onlineDetails(source, book);
  if (options['chapters'] != true || !active()) return;
  final chapters = await onlineDirectory(source, details);
  final readable = chapters.where((c) => c['volume'] != true).take(2).toList();
  if (readable.isEmpty) throw const FormatException('未找到可读章节');
  final chapter = readable.first;
  final String? next = readable.length == 2 ? readable.last['url'] : null;
  if (options['content'] != true || !active()) return;
  final type = source['bookSourceType'];
  if (type == 1 || type == 2) {
    await onlineMedia(source, chapter, audio: type == 1, nextChapter: next, book: details);
  } else {
    await onlineChapter(source, chapter, next, book: details);
  }
}

Stream<String> debugSource(Map source, bool rss, String term, {bool raw = false}) async* {
  final watch = Stopwatch()..start();
  String log(String text) => '[${watch.elapsedMilliseconds} ms] $text';
  String excerpt(String body) => body.length > 8192 ? '${body.substring(0, 8192)}…' : body;
  final key = term.trim();
  if (rss) {
    final String url = source['sourceUrl'];
    yield log('读取订阅列表 $url');
    if (raw) {
      final (_, body) = await sourceDocument(url, source: source, template: true);
      yield excerpt(body);
    } else {
      final rows = await subscribe(source, '', url);
      yield log('共 ${rows.length} 篇文章');
      for (final row in rows.take(20)) {
        yield "${row['title']}\n${row['link']}";
      }
    }
    return;
  }
  if (key.isEmpty) throw const FormatException('关键词不能为空');
  final toc = key.startsWith('++'), body = key.startsWith('--');
  final link = toc || body ? key.substring(2) : key;
  final direct = toc || body || RegExp('^https?://', caseSensitive: false).hasMatch(link);
  final split = direct ? -1 : key.indexOf('::');
  final String url = direct
      ? sourceUri(link).toString()
      : split > 0
      ? key.substring(split + 2)
      : source['searchUrl'] ?? '';
  if (url.isEmpty) throw const FormatException('未设置搜索地址');
  if (raw) {
    final (base, data) = await sourceDocument(url, source: source, key: key, template: !direct);
    yield log('网页源码 $base');
    yield excerpt(data);
    return;
  }
  Map row = {'url': url, 'title': '', 'isVolume': 0};
  String? next;
  Map? book;
  if (!body) {
    book = {'bookUrl': url, 'tocUrl': url, 'name': '', 'author': '', 'origin': source['bookSourceUrl']};
    if (!direct) {
      yield log(split > 0 ? '发现 ${key.substring(0, split)}' : '搜索 $key');
      final rows = await onlineResults(source, url, explore: split > 0, key: split > 0 ? '' : key);
      yield log('找到 ${rows.length} 本书');
      for (final row in rows.take(10)) {
        yield "${row['name']}  ${row['author']}\n${row['bookUrl']}";
      }
      if (rows.isEmpty) return;
      book = rows.first;
    }
    if (!toc) {
      yield log("详情 ${book['bookUrl']}");
      book = await onlineDetails(source, book);
      yield "${book['name']}  ${book['author']}";
    }
    yield log("目录 ${book['tocUrl']}");
    final entries = await onlineDirectory(source, book);
    yield log('共 ${entries.length} 章');
    for (final entry in entries.take(5)) {
      yield "${entry['title']}\n${entry['url']}";
    }
    final readable = entries.where((c) => c['volume'] != true).take(2).toList();
    if (readable.isEmpty) return;
    row = readable.first;
    if (readable.length == 2) next = readable.last['url'];
  }
  yield log("正文 ${row['url']}");
  final type = source['bookSourceType'];
  if (type == 1 || type == 2) {
    final links = await onlineMedia(source, row, audio: type == 1, nextChapter: next, book: book);
    yield log('共 ${links.length} 个媒体地址');
    yield links.take(10).join('\n');
  } else {
    final content = await onlineChapter(source, row, next, book: book);
    yield log('正文长度 ${content.length}');
    yield excerpt(content);
  }
}
