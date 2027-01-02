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
import 'diagnostics.dart';

part 'source_selectors.dart';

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
    final base = [chapter['baseUrl'], book['tocUrl'], book['bookUrl'], book['origin']]
        .whereType<String>()
        .map(Uri.tryParse)
        .whereType<Uri>()
        .where((uri) => uri.hasAuthority && (uri.scheme == 'https' || uri.scheme == 'http'))
        .firstOrNull;
    if (virtualVolume(chapter) && base != null) return sourceUri(base.toString());
    return sourceUri(url.split(RegExp(r',\s*\{')).first, base);
  } on FormatException {
    return null;
  }
}

Map? chapterWebSource(Map? source, Uri target) {
  if (source == null || target.scheme != 'https' || target.userInfo.isNotEmpty || target.host.isEmpty) return null;
  try {
    return loginOrigin(source).origin == target.origin ? source : null;
  } on FormatException {
    return null;
  }
}

Future<Uri?> chapterPayment(Map source, Map book, Map chapter) async {
  final url = chapterUri(book, chapter);
  if (url == null) throw const FormatException('章节地址无效');
  final String script = (_map(source['ruleContent'])['payAction'] ?? '').trim();
  if (script.isEmpty) throw const FormatException('书源未配置购买操作');
  final template = RegExp(r'^https?://', caseSensitive: false).hasMatch(script);
  final result = await evaluateSource(source, (input) =>
      _Rules(input, url, book: book, chapter: _chapterData(chapter, book))
          .run(script, null, url: template).toString().trim());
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
Future<T> evaluateSource<T>(Map source, T Function(Map source) evaluate, {
  Future<bool> Function(T result)? replay,
}) async {
  final replies = <String, String>{};
  final metadata = <String, List>{};
  final dictionaries = <int>{};
  final List<String>? logs = source[#debugLog];
  var remaining = 4 << 20;
  final deadline = DateTime.now().add(const Duration(seconds: 45));
  while (true) {
    final input = {...source, #replies: replies, #replyMeta: metadata, if (logs != null) #debugLog: <String>[]};
    try {
      final (result, trace) = await Isolate.run(() => (evaluate(input), input[#debugLog] as List<String>?));
      if (replay == null || !await replay(result)) {
        if (logs != null && trace != null) logs.addAll(trace.take(64 - logs.length));
        return result;
      }
      if (DateTime.now().isAfter(deadline)) throw const FormatException('脚本请求时间超限');
    } on ScriptDictionary catch (request) {
      if (!dictionaries.add(request.mode)) throw const FormatException('无法载入简繁词典');
      await renderChapter('', request.mode, 0);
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

Map scriptSource(Map source) => {
  'variable': source[#variable] ?? '',
  for (final field in ['sourceUrl', 'sourceName', 'bookSourceUrl', 'bookSourceName', 'bookSourceType'])
    if (source[field] != null) field: source[field],
};

Map _chapterData(Map row, Map? book) => {
  ...row,
  'title': row['rawTitle'] ?? row['title'] ?? '',
  'url': row['url'] ?? '',
  'bookUrl': row['bookUrl'] ?? book?['bookUrl'] ?? '',
  'index': row['index'] ?? 0,
  for (final (flag, field) in const [('isVolume', 'volume'), ('isVip', 'vip'), ('isPay', 'pay')])
    flag: row[flag] == 1 || row[flag] == true || row[field] == true,
};

class _Rules {
  _Rules(this.source, this.base, {this.chapter, this.book, this.nextChapter, this.article, this.initialBook = false}) {
    if (chapter?['variable'] case final String saved when saved.isNotEmpty) {
      if (utf8.encode(saved).length > 65536) throw const FormatException('章节变量超出限制');
      final stored = _map(saved);
      if (stored.length > 128 || stored.values.any((value) => value is! String)) {
        throw const FormatException('章节变量无效');
      }
      values = Map<String, String?>.from(stored);
    }
  }
  final Map source;
  final Uri base;
  final Map? article;
  final bool initialBook;
  Map? book, chapter;
  final String? nextChapter;
  final _elapsed = Stopwatch();
  Map<String, String?> values = {};

  void put(Map<String, String?> changes) {
    values.addAll(changes);
    final encoded = jsonEncode({...values}..removeWhere((_, v) => v == null));
    if (values.length > 128 || utf8.encode(encoded).length > 65536) {
      throw const FormatException('书源变量超出限制');
    }
    if (chapter != null && changes.isNotEmpty) chapter!['variable'] = encoded;
  }

  void putBook(Map<String, String?> changes) {
    if (changes.isEmpty || book == null) return;
    final data = {..._map(book!['variable']), ...changes}..removeWhere((_, value) => value == null);
    final encoded = jsonEncode(data);
    if (utf8.encode(encoded).length > 1024 * 1024) throw const FormatException('书籍变量超出限制');
    book = {...book!, 'variable': encoded};
  }

  String get(String key) => switch (key) {
    'bookName' when book != null => book!['name'] ?? '',
    'title' when chapter != null => chapter!['title'] ?? '',
    _ when values.containsKey(key) && (chapter == null || (values[key] ?? '').isNotEmpty) => values[key] ?? '',
    _ => _map(book?['variable'])[key] ?? '',
  };

  dynamic run(String code, dynamic value, {dynamic src, bool url = false, int page = 1, String key = ''}) {
    if (_elapsed.elapsedMilliseconds > 3000) throw const FormatException('本页书源脚本运行超时');
    _elapsed.start();
    try {
      return sourceScript(
        code,
        {
          'source': scriptSource(source),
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
        onBookPut: putBook,
        onReverseToc: initialBook ? (value) => book!['reverseToc'] = value : null,
        logs: source[#debugLog],
        query: scriptQuery,
        replies: source[#replies] ?? const {},
        library: source['jsLib'] ?? '',
        url: url,
        page: page,
      );
    } finally {
      _elapsed.stop();
    }
  }

  dynamic apply(dynamic row, String rule, {required bool list, String? body, bool stringList = false}) {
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
      } else if (list && code.startsWith(':')) {
        result = _regexRows(code, result);
      } else {
        final input = i == 0
            ? row
            : result is String
            ? _document(result)
            : result;
        if (stringList) {
          final values = _plainField(input, code, stringList: true);
          result = values.isEmpty ? <String>[] : values.split('\n');
        } else {
          result = list
              ? [for (final item in _select(input, code)) item is Element ? item.outerHtml : item]
              : _plainField(input, code);
        }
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
        'source': scriptSource(source),
        'result': {'body': body, 'status': status, 'message': message, 'contentType': contentType},
      },
      query: scriptQuery,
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
  final void Function(String)? capture = Zone.current[#debugDocument];
  capture?.call(body);
  return (reply.base, body);
}

bool _zipDocument(Uint8List data) =>
    data.length >= 4 && data[0] == 80 && data[1] == 75 && data[2] == 3 && data[3] == 4;

Future<String> sharedJsonDocument(Uint8List data, {String charset = ''}) async {
  if (_zipDocument(data)) {
    return utf8.decode(await sharedJsonArchive(data));
  }
  return _decode(data, charset);
}

// A layout and a DirectLinkUpload document may both be ZIPs containing one JSON file.
Future<({String? json, Map? layout})> sharedConfigArchive(Uint8List data) async {
  if (!_zipDocument(data) || data.length > 32 << 20) throw const FormatException('配置压缩包无效或过大');
  try {
    final package = await readerPackage(data);
    final Map config = package['config'];
    if (config.containsKey('textColor') && config.containsKey('textColorNight')) {
      return (json: null, layout: package);
    }
  } on FormatException {
    // A single shared JSON file can use any leaf name, including readConfig.json.
  }
  return (json: await sharedJsonDocument(data), layout: null);
}

Future<_Response> _importResponse(String path) {
  const marker = '#requestWithoutUA';
  final omit = path.endsWith(marker);
  return _request(omit ? path.substring(0, path.length - marker.length) : path,
      source: const {}, withoutUserAgent: omit);
}

Future<Uint8List> sourceConfigBytes(String path) async => (await _importResponse(path)).data;

Future<String> sourceJson(String path) async {
  final reply = await _importResponse(path);
  return sharedJsonDocument(reply.data, charset: reply.charset);
}

Future<({String? json, Map? layout})> sourceConfigDocument(String path) async {
  final reply = await _importResponse(path);
  final mime = reply.contentType?.split(';').first.trim().toLowerCase();
  if ((mime == 'application/zip' || mime == 'application/octet-stream') && _zipDocument(reply.data)) {
    return sharedConfigArchive(reply.data);
  }
  return (json: await sharedJsonDocument(reply.data, charset: reply.charset), layout: null);
}

// Some import endpoints return the URL of another document. A site approved
// by the user cannot authorize the next request on their behalf.
Future<String?> linkedJsonDocument(String text, Future<bool> Function(String origin) confirm, {
  Future<String?> Function(String url) fetch = sourceJson,
  String label = '配置',
  bool confirmedFirst = false,
  bool followLinks = true,
  Future<void> Function()? validate,
}) async {
  final seen = <String>{};
  for (;;) {
    if (text.length > 8 << 20) throw FormatException('$label过大');
    text = text.trim();
    if (text.startsWith('[') || text.startsWith('{')) return text;
    if (!followLinks && seen.isNotEmpty) throw FormatException('下载的$label格式无效');
    final Uri url;
    try {
      url = sourceUri(text);
    } on FormatException {
      throw FormatException('请选择 JSON 格式的$label或 HTTP(S) 地址');
    }
    if (!seen.add(url.removeFragment().toString()) || seen.length > 6) {
      throw FormatException('$label地址循环或层级过多');
    }
    if (!(confirmedFirst && seen.length == 1) && !await confirm(url.origin)) return null;
    await validate?.call();
    try {
      final data = await fetch(url.toString());
      if (data == null) return null;
      text = data;
    } on Exception {
      throw FormatException('下载$label失败');
    }
    await validate?.call();
  }
}

// Direct-link rules may read their upload response, without a source session
// or replay of any additional network requests requested by a script.
Future<String> uploadedLink(Uri base, String body, String rule) => Isolate.run(() {
  try {
    final result = _value(_document(body), rule, _Rules(const {}, base)).trim();
    if (result.isEmpty || result.length > 8192 || result.contains(RegExp(r'[\x00-\x1f]'))) {
      throw const FormatException();
    }
    return sourceUri(result).toString();
  } catch (_) {
    throw const FormatException('上传结果中未解析到下载地址，请检查下载 URL 规则');
  }
});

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

Future<_Response> _speechResponse(Map engine, String text, int rate, void Function(void Function()) cancel,
    {Future<void> Function(List<int>)? receive}) async {
  final trusted = await AliyunSpeech.matches(engine);
  final token = trusted ? await AliyunSpeech.read(engine) : null;
  if (trusted && token == null) throw const FormatException('请先登录阿里云语音');
  try {
    final url = token != null ? token.request(text, rate) : await Isolate.run(() => speechRequest(engine, text, rate));
    return await _request(url, source: engine, optionsAllowed: true, cancel: cancel,
        speech: true, speechChunk: receive, aliyun: token);
  } catch (_) {
    // URLs and provider errors may expose text, account IDs or credentials.
    throw const FormatException('未能获取完整语音，请检查网络、登录状态或朗读引擎');
  }
}

Future<Uint8List> onlineSpeech(Map engine, String text, int rate, void Function(void Function()) cancel) async {
  final data = (await _speechResponse(engine, text, rate, cancel)).data;
  if (data.isEmpty) throw const FormatException('未收到语音数据');
  return data;
}

Future<void> streamOnlineSpeech(
  Map engine, String text, int rate, void Function(void Function()) cancel,
  Future<void> Function(List<int> chunk) receive,
) async {
  await _speechResponse(engine, text, rate, cancel, receive: receive);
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

Future<String?> webFileHeader(Uri url, Map source) async {
  String? name;
  await _request(url.toString(), source: source, bookFile: true, metadata: (headers) {
    final raw = headers.value('content-disposition');
    if (raw != null) {
      final fields = HeaderValue.parse(raw, preserveBackslash: true).parameters;
      final encoded = RegExp("^([^']+)'[^']*'(.+)").firstMatch(fields['filename*'] ?? '');
      if (encoded != null) {
        try {
          final bytes = latin1.encode(Uri.decodeQueryComponent(encoded[2]!.replaceAll('+', '%2B'), encoding: latin1));
          name = decodeSource(encoded[1]!, bytes);
        } on FormatException {
          // An invalid extended name can coexist with a usable plain filename.
        }
      }
      name ??= fields['filename'];
    }
    if (headers.value('location') case final String target when name == null) {
      name = sourceUri(target, url).pathSegments.lastOrNull;
    }
  });
  return name;
}

Future<void> downloadWebFile(Uri url, Map source, File file) async {
  if (url.data case final data?) {
    if (!data.isBase64 || data.contentText.length > 16 << 20) throw const FormatException('书籍数据无效或过大');
    final bytes = data.contentAsBytes();
    if (bytes.isEmpty) throw const FormatException('书籍文件为空');
    await file.writeAsBytes(bytes);
    return;
  }
  await _request(url.toString(), source: source, output: file, bookFile: true);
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

// Keep the cancellation callback out of the rule maps sent to parser isolates.
Future<T> cancellableSourceRequest<T>(
  Future<T> Function() action,
  void Function(void Function()) register, {
  void Function(void Function())? unregister,
}) => runZoned(action, zoneValues: {#cancelSourceRequest: register, #releaseSourceRequest: unregister});

/// Owns the HTTP requests of concurrent source operations. A timeout closes only
/// the affected operation. Calling cancel() leaves the group ready for a refresh.
class SourceRequestGroup {
  final _operations = <void Function()>{};

  void cancel() {
    // Closing a live HttpClient can synchronously release the request and its
    // operation. Detach the current batch before invoking any callbacks.
    final operations = _operations.toList();
    _operations.clear();
    for (final stop in operations) {
      stop();
    }
  }

  Future<T> run<T>(Future<T> Function() action, {Duration? timeout}) async {
    final pending = <void Function()>{};
    var stopped = false;
    void stop() {
      stopped = true;
      final requests = pending.toList();
      pending.clear();
      for (final close in requests) {
        close();
      }
    }
    _operations.add(stop);
    try {
      final future = cancellableSourceRequest(action, (close) {
        if (stopped) {
          close();
        } else {
          pending.add(close);
        }
      }, unregister: pending.remove);
      return await (timeout == null ? future : future.timeout(timeout));
    } finally {
      _operations.remove(stop);
      stop();
    }
  }
}

Map _sourceRequestPlan(Map source, String kind, String method, {
  Map options = const {}, bool withoutUserAgent = false, bool speechLogin = false,
}) =>
    _plan({
      'action': 'request',
      'kind': kind,
      'method': method,
      if (speechLogin) 'speechLogin': true,
      'headers': [
        if (!withoutUserAgent) ['User-Agent', sourceUserAgent],
        for (final headers in [_map(source['header']), _map(options['headers'])])
          for (final entry in headers.entries) [entry.key.toString(), entry.value.toString()],
      ],
    });

// The native player may follow redirects and request HLS segments from
// other origins. Pass only the public headers, never a source session.
Map<String, String> audioStreamHeaders(Map source) {
  final header = source['header'];
  // A direct audio URL can play without evaluating a dynamic header rule.
  final dynamicRule = header is String && _script.matchAsPrefix(header.trimLeft()) != null;
  return Map<String, String>.from(_sourceRequestPlan(dynamicRule ? const {} : source, 'audio', 'GET')['headers']);
}

Future<_Response> _request(
  String path, {
  required Map source,
  bool withoutUserAgent = false,
  File? output,
  bool audio = false,
  bool bookFile = false,
  void Function(HttpHeaders)? metadata,
  bool script = false,
  bool speech = false,
  AliyunSpeech? aliyun,
  Future<void> Function(List<int> chunk)? speechChunk,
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
      : bookFile
      ? 'book'
      : 'document';
  final loginSource = speech && aliyun == null ? speechLoginSource(source) : null;
  if (loginSource != null && loginOrigin(loginSource).origin != url.origin) {
    throw const FormatException('登录后不可切换朗读服务地址');
  }
  final plan = _sourceRequestPlan(source, kind, metadata != null ? 'HEAD' : (options['method'] ?? 'GET').toString(),
      options: options, withoutUserAgent: withoutUserAgent, speechLogin: loginSource != null);
  final int limit = plan['limit'];
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  if (withoutUserAgent) client.userAgent = null;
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
      if (source[#rssFilter] == true && !rssResourceAllowed(source, target)) {
        throw const FormatException('该地址被订阅源的资源规则拦截');
      }
      final request = await client.openUrl(method, target);
      request.followRedirects = false;
      for (final entry in (plan['headers'] as Map).entries) {
        request.headers.set(entry.key, entry.value);
      }
      if (aliyun != null) await aliyun.authorize(request, source);
      final session = plan['session'] && target.origin == url.origin && (!speech || count == 0 && loginSource != null)
          ? await sourceSession(loginSource ?? source, target) : null;
      if (session != null) request.headers.set(HttpHeaders.cookieHeader, session.header);
      if (method == 'POST') {
        final body = options['body'] ?? '';
        request.headers.contentType ??= ContentType('application', 'x-www-form-urlencoded');
        request.add(utf8.encode(body is String ? body : jsonEncode(body)));
      }
      final response = await request.close();
      final updates = response.headers[HttpHeaders.setCookieHeader];
      if (session != null && !closed && updates != null && (!speech || [1, true].contains(source['enabledCookieJar']))) {
        await session.receive(updates);
      }
      if (metadata != null) {
        if (response.statusCode < 400) metadata(response.headers);
        return (base: target, data: Uint8List(0), charset: '', status: response.statusCode,
            message: response.reasonPhrase, contentType: null);
      }
      // HttpClientResponse.isRedirect only recognizes 303 after a POST.
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        if (login || aliyun != null) throw const FormatException('登录请求不允许重定向');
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
      if (aliyun != null && (response.statusCode == HttpStatus.unauthorized ||
          response.headers.contentType?.mimeType == 'application/json')) {
        await aliyun.checkError(source, response.statusCode, response);
        throw const FormatException('阿里云语音未返回有效音频');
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
      if (speech) {
        final type = response.headers.contentType?.mimeType ?? '';
        if (!_plan({'action': 'speechContent', 'pattern': source['contentType'] ?? '', 'mime': type})['matched']) {
          throw const FormatException('朗读服务返回的音频类型与规则不符');
        }
        if (aliyun == null && (source['loginCheckJs'] as String?)?.trim().isNotEmpty == true) {
          await _checkSpeechLogin(source, target, response.statusCode, response.reasonPhrase, type);
        }
        if (response.contentLength > limit) throw const FormatException('语音数据过大');
      }
      if (speechChunk != null) {
        var size = 0;
        await for (final chunk in response) {
          size += chunk.length;
          if (size > limit) throw const FormatException('语音数据过大');
          if (closed) throw const HttpException('请求已取消');
          await speechChunk(chunk);
        }
        if (size == 0) throw const FormatException('未收到语音数据');
        return reply(Uint8List(0), '');
      }
      if (output != null) {
        final type = response.headers.contentType?.mimeType ?? '';
        final plain = bookFile && const {'text/plain', 'text/markdown'}.contains(type);
        if ((type.startsWith('text/') && !plain) || type == 'application/json' ||
            (bookFile && type == 'application/xhtml+xml')) {
          throw FormatException(bookFile ? '未收到书籍文件' : '未收到媒体文件');
        }
        if (response.contentLength > limit) throw FormatException(bookFile ? '书籍文件过大' : '媒体文件过大');
        final file = await output.open(mode: FileMode.write);
        var size = 0;
        try {
          await for (final chunk in response.timeout(const Duration(seconds: 35))) {
            size += chunk.length;
            if (size > limit) throw FormatException(bookFile ? '书籍文件过大' : '媒体文件过大');
            await file.writeFrom(chunk);
          }
          if (size == 0) throw FormatException(bookFile ? '书籍文件为空' : '媒体文件为空');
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
    final void Function(void Function())? register = cancel ?? Zone.current[#cancelSourceRequest];
    register?.call(close);
    return await fetch().timeout(Duration(seconds: plan['timeout']));
  } finally {
    if (cancel == null) {
      final void Function(void Function())? unregister = Zone.current[#releaseSourceRequest];
      unregister?.call(close);
    }
    close();
    if (release) _plan({'action': 'rate', 'key': rateKey});
  }
}

// Keep binary audio, headers and cookies outside the rule VM, including in
// streaming mode. A failed login check must occur before any audio delivery.
Future<void> _checkSpeechLogin(Map source, Uri target, int status, String message, String mime) =>
    Isolate.run(() => checkSourceLogin(source, target, '', status, message, mime));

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

Map<String, Object> sourceButtonStyle(Object? style) => {
  if (style is Map) ...{
    if (style['layout_flexGrow'] case final num grow when grow > 0 && grow <= 100) 'grow': grow,
    if (style['layout_flexBasisPercent'] case final num basis when basis >= 0 && basis <= 1) 'basis': basis,
    'wrap': style['layout_wrapBefore'] == true,
  },
};

List<Map> _categoryRows(Map source, {bool rss = false}) {
  String value = (source[rss ? 'sortUrl' : 'exploreUrl'] ?? '').trim();
  if (_script.matchAsPrefix(value) != null) {
    final base = Uri.parse(source[rss ? 'sourceUrl' : 'bookSourceUrl']);
    final items = _Rules(source, base).apply('', value, list: false);
    value = items == null ? '' : items is String ? items.trim() : jsonEncode(items);
  }
  if (value.isEmpty) return [];
  if (value.startsWith('[')) {
    final rows = jsonDecode(value) as List;
    return [
      for (final row in rows)
        if (row is Map && row['title'] is String)
          {'title': row['title'], 'url': row['url'] as String?, ...sourceButtonStyle(row['style'])},
    ];
  }
  final categories = <Map>[];
  for (final item in value.split(RegExp(r'(?:&&|\r?\n)+'))) {
    final split = item.indexOf('::');
    if (item.trim().isEmpty) continue;
    categories.add({
      'title': (split < 0 ? item : item.substring(0, split)).trim(),
      'url': split < 0 ? null : item.substring(split + 2).trim(),
    });
  }
  return categories;
}

Map<String, String> sourceCategories(Map source, bool rss) => {
  for (final row in _categoryRows(source, rss: rss))
    if (row['url'] != null && row['title'] != '') row['title']: row['url'],
};

// Keep dynamic category URLs in memory only. They may depend on private source variables.
class ExploreCategoriesCache {
  final _entries = <String, ((Object?, String?, String?), Future<List<Map>>)>{};
  void remove(String origin) => _entries.remove(origin);

  Future<List<Map>> load(Map source) async {
    final String origin = source['bookSourceUrl'];
    final key = (source['lastUpdateTime'], source['exploreUrl'] as String?, source[#variable] as String?);
    final entry = _entries[origin];
    if (entry != null && entry.$1 == key) return entry.$2;
    final pending = evaluateSource(source, _categoryRows);
    if (_entries.length >= 32) _entries.remove(_entries.keys.first);
    _entries[origin] = (key, pending);
    try {
      return await pending;
    } catch (_) {
      if (_entries[origin]?.$2 == pending) _entries.remove(origin);
      rethrow;
    }
  }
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

List<dynamic> _branches(String rule, List<dynamic> Function(String) read, {bool skipEmpty = false}) {
  if (!rule.contains('&&') && !rule.contains('||') && !rule.contains('%%')) return read(rule);
  final parts = ruleParts(rule, 3);
  if (parts.length <= 2) return read(rule);
  final lists = <List<dynamic>>[];
  for (final part in parts.skip(1)) {
    final rows = read(part.trim());
    if (parts.first == '||' && rows.isNotEmpty) return rows;
    if (rows.isNotEmpty || !skipEmpty) lists.add(rows);
  }
  if (parts.first != '%%') return lists.expand((items) => items).toList();
  final result = [];
  if (lists.isEmpty) return result;
  for (var i = 0; i < lists.first.length; i++) {
    for (final items in lists) {
      if (i < items.length) result.add(items[i]);
    }
  }
  return result;
}

List<dynamic> _select(dynamic root, String path) => _branches(path, (part) {
  final rows = _selectOne(root, part);
  // A definite JSONPath can name the array itself. Wildcard matches are already rows.
  if (rows case [List items] when !part.contains('..') && !part.contains(RegExp(r'[*?,]|\[[^\]]*:'))) {
    if (items.length > 100000) throw const FormatException('规则结果过多');
    return items;
  }
  return rows;
});

final _cssPrefix = RegExp(r'^@css:', caseSensitive: false);
final _indexed = RegExp(r'(?:[.!][\d :\-]+|\[[!\d ,:\-]+\])$');
final _space = RegExp(r'[\s\u00a0]+');

String _ownText(Element element) => element.nodes.map((node) {
  if (node is Text) return node.data;
  return node is Element && node.localName == 'br' ? ' ' : '';
}).join().replaceAll(_space, ' ').trim();

List<Element> _matches(Node root, String selector, bool css) {
  if (!css && (selector.isEmpty || selector == 'children')) return root.children;
  List<Element> query(String path) =>
      root is Element ? root.querySelectorAll(path) : (root as Document).querySelectorAll(path);
  final name = css ? null : RegExp(r'^(class|id|tag|text)\.([^.]+)').firstMatch(selector);
  if (name != null) {
    final value = name[2]!, lower = value.toLowerCase();
    final children = query('*');
    return [
      for (final item in [if (root is Element) root, ...children])
        if (switch (name[1]) {
          'class' => item.classes.any((c) => c.toLowerCase() == lower),
          'id' => item.id == value,
          'tag' => item.localName == lower,
          _ => _ownText(item).toLowerCase().contains(lower),
        }) item,
    ];
  }
  if (_extendedCss.hasMatch(selector)) return _JsoupSelector(root, query).select(selector);
  final result = query(selector);
  if (root is Element && (selector == root.localName || selector == '#${root.id}' ||
      selector.startsWith('.') && root.classes.contains(selector.substring(1)))) {
    result.insert(0, root);
  }
  return result;
}

List<dynamic> _selectOne(dynamic root, String path) {
  final css = path.trimLeft().startsWith(_cssPrefix);
  path = path.trim().replaceFirst(RegExp(r'^@(css|json):', caseSensitive: false), '');
  if (path.isEmpty) return [root];
  if (root is! Element && root is! Document) return _jsonPath(root, path);
  if (_xpathRule(path)) return _xpath(root, path.replaceFirst(_xpathPrefix, ''));
  var rows = [root];
  for (final rule in !css && path.contains('@') ? ruleParts(path, 0).skip(1) : [path]) {
    if (rule.isEmpty) continue;
    Map plan([int? count]) => _plan({'action': 'selector', 'rule': rule, 'count': ?count});
    final int end = !css && _indexed.hasMatch(rule) ? plan()['end'] : rule.length;
    final selector = rule.substring(0, end);
    final indexes = <int, List>{};
    final next = <Element>[];
    for (final node in rows) {
      final matches = _matches(node, selector, css);
      if (end == rule.length) {
        next.addAll(matches);
      } else {
        final selected = indexes.putIfAbsent(matches.length, () => plan(matches.length)['indexes']);
        for (final at in selected) {
          next.add(matches[at]);
        }
      }
      if (next.length > 100000) throw const FormatException('规则结果过多');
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

String _text(Element node) {
  final buffer = StringBuffer();
  void visit(Node child) {
    if (child is Text) buffer.write(child.data);
    if (child is! Element || ['script', 'style', 'noscript'].contains(child.localName)) return;
    if (child.localName == 'br') buffer.writeln();
    for (final inner in child.nodes) {
      visit(inner);
    }
    if (['p', 'div', 'li', 'h1', 'h2', 'h3'].contains(child.localName)) buffer.writeln();
  }

  visit(node);
  return buffer.toString().trim();
}

String sourceField(dynamic row, String? expression) => _value(row, expression, _Rules(const {}, Uri()));

// Only parse values supplied by this script. No network, storage or nested script execution here.
Object scriptQuery(List args) {
  if (args case ['url', String path, String? base]) {
    final uri = sourceUri(path, base == null || base.isEmpty ? null : sourceUri(base));
    final params = <String, String>{};
    for (final pair in uri.query.split('&')) {
      final index = pair.indexOf('=');
      if (index >= 0) params[pair.substring(0, index)] = Uri.decodeQueryComponent(pair.substring(index + 1));
    }
    return {
      'host': uri.host, 'origin': uri.origin, 'pathname': uri.path, 'searchParams': uri.hasQuery ? params : null,
    };
  }
  if (args.length < 3 || args[1] is! String || (args[1] as String).length > 4096) {
    throw const FormatException('无效的书源查询');
  }
  final rule = (args[1] as String).replaceFirst(RegExp(r'^@@'), '');
  final root = args[2] is String ? _document(args[2]) : args[2];
  if (args case ['strings', _, _, String? base]) {
    final list = const LineSplitter().convert(_plainField(root, rule));
    if (base == null) return list;
    return [for (final item in list) sourceUri(item, Uri.parse(base)).toString()];
  }
  if (args case ['elements', _, _]) {
    final rows = rule.startsWith(':') ? _regexRows(rule, args[2]) : _select(root, rule);
    if (rows.length > 4096) throw const FormatException('书源查询结果过多');
    final result = [];
    var remaining = 4 << 20;
    for (final row in rows) {
      if (row is! Element) {
        result.add(row);
        continue;
      }
      final outer = row.outerHtml;
      remaining -= outer.length;
      if (remaining < 0) throw const FormatException('书源查询结果过大');
      result.add({
        'outer': outer, 'html': row.innerHtml, 'tag': row.localName, 'text': _text(row).replaceAll(_space, ' '),
        'own': _ownText(row),
        'attrs': {for (final a in row.attributes.entries) a.key.toString(): a.value},
      });
    }
    return result;
  }
  throw const FormatException('无效的书源查询');
}

List _regexRows(String rule, dynamic text) =>
    _plan({'action': 'regexRows', 'rule': rule.substring(1), 'text': text.toString()})['rows'];

final _capture = RegExp(r'\$([0-9]{1,2})');

String _captured(List row, Match match) {
  final index = int.parse(match[1]!);
  if (index == 0) return match[0]!;
  return index < row.length ? row[index]?.toString() ?? '' : '';
}

String _value(dynamic row, String? expression, _Rules context, {bool first = false, bool stringList = false}) {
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
    final result = context.apply(row, expression, list: false, stringList: stringList);
    if (result == null) return '';
    if (stringList && result is List) return result.whereType<String>().join('\n');
    if (stringList && result is! String) return '';
    return result is List ? result.join('\n') : result.toString();
  }
  if (expression.contains('{{') || _get.hasMatch(expression)) {
    // Substitute saved text only after identifying code, so values never become scripts.
    final start = expression.indexOf('##', expression.lastIndexOf('}}') + 1);
    final template = start < 0 ? expression : expression.substring(0, start);
    final expanded = template.replaceAllMapped(RegExp(r'\$([0-9]{1,2})|@get:\{([^}]+)\}|\{\{(.*?)\}\}', dotAll: true, caseSensitive: false), (m) {
      if (m[1] != null) return row is List ? _captured(row, m) : m[0]!;
      if (m[2] != null) return context.get(m[2]!);
      final text = m[3]!.trim();
      if (text.startsWith('@') || text.startsWith(r'$.') || text.startsWith(r'$[') || text.startsWith('//')) {
        return _plainField(row, text);
      }
      final raw = row is Element
          ? row.outerHtml
          : row is Document
          ? row.outerHtml
          : row;
      final value = context.run(text, raw);
      if (stringList && value is List) return value.whereType<String>().join('\n');
      return value?.toString() ?? '';
    });
    return start < 0 ? expanded : _replaceField(expanded, expression.substring(start).split('##'));
  }
  return _plainField(row, expression, first: first, stringList: stringList);
}

String _outerHtml(dynamic item, bool clean) {
  if (!clean) return item.outerHtml;
  if (item is Element && (item.localName == 'script' || item.localName == 'style')) return '';
  if (item.querySelector('script,style') == null) return item.outerHtml;
  final copy = item.clone(true);
  for (final node in copy.querySelectorAll('script,style')) {
    node.remove();
  }
  return copy.outerHtml;
}

String _plainField(dynamic row, String? expression, {bool first = false, bool stringList = false}) {
  if (expression == null || expression.isEmpty) return '';
  final sections = expression.split('##');
  if (row is List && _capture.hasMatch(sections.first)) {
    return _replaceField(sections.first.replaceAllMapped(_capture, (m) => _captured(row, m)), sections);
  }
  final results = _branches(sections.first, (path) {
    final dom = row is Element || row is Document;
    var field = 'text';
    final html = dom && !_xpathRule(path);
    if (html) {
      final css = path.startsWith(_cssPrefix);
      if (css) path = path.substring(5);
      final parts = path.contains('@') ? ruleParts(path, 1) : const <String>[];
      final i = parts.length > 2 ? path.length - parts.last.length - 1 : -1;
      if (i >= 0 || ['text', 'textNodes', 'ownText', 'html', 'all', 'href', 'src', 'title'].contains(path) ||
          (row is Element && row.attributes.containsKey(path))) {
        field = path.substring(i + 1);
        path = i == -1 ? '' : path.substring(0, i);
      }
      if (css && path.isNotEmpty) path = '@css:$path';
    }
    final values = <String>[];
    final attributes = <String>{};
    for (final item in _selectOne(row, path)) {
      if (item == null) continue;
      if (stringList && item is List) {
        values.addAll(item.whereType<String>());
        continue;
      }
      if (item is! Element && item is! Document) {
        values.add(item.toString());
        continue;
      }
      final Element node = item is Document ? item.body ?? item.documentElement! : item as Element;
      final String value = switch (field) {
        'html' || 'all' => _outerHtml(item, field == 'html'),
        'text' => _text(node).replaceAll(_space, ' '),
        'textNodes' => node.nodes.whereType<Text>().map((n) => n.data.trim()).where((s) => s.isNotEmpty).join('\n'),
        'ownText' => _ownText(node),
        _ => node.attributes[field] ?? '',
      };
      if (value.trim().isEmpty) continue;
      if (!const {'text', 'textNodes', 'ownText', 'html', 'all'}.contains(field) && !attributes.add(value)) continue;
      values.add(value);
      if (first && html) break;
    }
    return values;
  }, skipEmpty: true);
  if (stringList) return results.map((s) => _replaceField(s.trim(), sections).trim()).join('\n');
  final value = first && (row is Element || row is Document) && !_xpathRule(sections.first)
      ? results.firstOrNull ?? '' : results.join('\n');
  return _replaceField(value.trim(), sections).trim();
}

String _replaceField(String value, List<String> sections) {
  if (sections.length < 2 || sections[1].isEmpty) return value;
  return _plan({'action': 'replace', 'text': value, 'pattern': sections[1],
    'replacement': sections.length > 2 ? sections[2] : '', 'first': sections.length > 3})['text'];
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

List _listItems(String body, dynamic root, _Rules context, String expression) {
  final path = expression.replaceFirst(RegExp(r'^-?\+?'), '');
  if (_script.hasMatch(path)) return context.apply(root, path, list: true, body: body);
  return path.startsWith(':') ? _regexRows(path, body) : _select(root, path);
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
  final rows = _listItems(body, root, context, expression);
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
  final link = const {'bookUrl', 'coverUrl', 'tocUrl', 'url', 'link', 'image'}.contains(key);
  final value = _value(row, rule, scope ?? _Rules(const {}, base), first: link);
  if (key == 'author') return bookAuthor(value);
  if (key == 'intro') {
    return normalizeOnlineSpaces(value.contains('<') ? _text(html.parse(value).body!) : value).trim();
  }
  if (value.isEmpty || !link) return value;
  return sourceUri(value, base).toString();
}

Future<bool> canLoadCover(bool onlyWifi) async =>
    !onlyWifi || (await Connectivity().checkConnectivity()).contains(ConnectivityResult.wifi);

Future<String> lookupCover(String url, String rule, String name) async {
  final (base, body) = await sourceDocument(url, key: name, template: true);
  return Isolate.run(() => _field(_document(body), rule, base, 'coverUrl'));
}

// v1.3.1's bundled rules use this Jsoup operation before extracting the definition.
final _dictJsoup = RegExp(
  r'^@js:var jsoup = org\.jsoup\.Jsoup\.parse\(result\)\s+'
  r'jsoup\.select\("([#.\w,-]+)"\)\.remove\(\)\s+jsoup\.select\("([#.\w-]+)"\)\.html\(\)$',
);

String _dictionaryHtml(String body, String rule, Uri base) {
  final jsoup = _dictJsoup.firstMatch(rule);
  String value;
  if (jsoup != null) {
    final page = html.parse(body);
    for (final node in page.querySelectorAll(jsoup[1]!)) {
      node.remove();
    }
    value = page.querySelectorAll(jsoup[2]!).map((node) => node.innerHtml).join('\n');
  } else {
    value = rule.isEmpty ? body : _value(_document(body), rule, _Rules(const {}, base));
  }
  // Android renders the result as styled text. Don't fetch embedded resources.
  final content = html.parse(value).body!;
  for (final node in content.querySelectorAll('script,style,link,base,iframe,object,svg,picture,video,audio,img')) {
    node.remove();
  }
  for (final element in content.querySelectorAll('*')) {
    final href = element.attributes['href'];
    element.attributes.removeWhere((name, _) => name != 'color');
    if (element.localName == 'a' && href != null) {
      try {
        element.attributes['href'] = sourceUri(href, base).toString();
      } on FormatException {
        // Keep the label of an invalid link as ordinary text.
      }
    }
  }
  return content.innerHtml;
}

Future<String> dictionaryLookup(Map rule, String word) async {
  final (base, body) = await sourceDocument(rule['urlRule'], key: word, template: true);
  final String show = rule['showRule'] ?? '';
  return Isolate.run(() => _dictionaryHtml(body, show.trim(), base));
}

bool hasSearchCover(Map source) => (_map(source['ruleSearch'])['coverUrl'] ?? '').trim().isNotEmpty;

bool matchesBookUrl(String pattern, String url) =>
    _plan({'action': 'bookUrl', 'pattern': pattern, 'url': url})['matched'];

// A URL added through a pattern may belong to a different host. Reloading
// the source for a deferred directory must not restore its original headers.
Map _linkedBookSource(Map source, Map? book) {
  final String pattern = source['bookUrlPattern'] ?? '';
  final String? url = book?['bookUrl'];
  if (url == null || pattern.isEmpty || pattern == 'NONE') return source;
  try {
    final root = Uri.tryParse(source['bookSourceUrl'] ?? '');
    if (root != null && root.host.isNotEmpty && const {'http', 'https'}.contains(root.scheme) &&
        root.origin == sourceUri(url).origin) {
      return source;
    }
    if (!matchesBookUrl(pattern, url)) return source;
  } on FormatException {
    return source;
  }
  return {...source}..remove('header')..remove(#session);
}

final _bookNameSuffix = RegExp(r'\s+作\s*者.*|\s+\S+\s+著');

({Uri url, String? type}) webFileTarget(String raw, [Uri? base]) {
  // Result links are data. Only the extension hint from URL options is needed for a download.
  final split = raw.indexOf(RegExp(r',\s*\{'));
  final value = (split < 0 ? raw : raw.substring(0, split)).trim();
  final hint = split < 0 ? null : _map(raw.substring(split + 1))['type'];
  final type = hint is String && RegExp(r'^[a-zA-Z0-9]{1,5}$').hasMatch(hint) ? hint.toLowerCase() : null;
  if (value.toLowerCase().startsWith('data:')) {
    final data = UriData.parse(value);
    if (!data.isBase64 || data.contentText.length > 16 << 20) throw const FormatException('书籍数据无效或过大');
    return (url: data.uri, type: type);
  }
  return (url: sourceUri(value, base), type: type);
}

Map _bookFields(dynamic row, Map rules, _Rules scope, {required bool details}) {
  final book = scope.book!;
  String read(String key) => _field(row, rules[key == 'latestChapterTitle' ? 'lastChapter' : key], scope.base, key, scope);
  final rename = details && (rules['canReName'] ?? '').trim().isNotEmpty;
  for (final key in ['name', 'author']) {
    var value = read(key);
    if (key == 'name') value = value.replaceAll(_bookNameSuffix, '').trim();
    if (value.isNotEmpty && (rename || (book[key] ?? '').isEmpty)) book[key] = value;
    book[key] ??= '';
    if (key == 'name' && book[key].isEmpty) return book;
  }
  for (final key in ['kind', 'wordCount', 'latestChapterTitle', 'intro', 'coverUrl']) {
    try {
      var value = read(key);
      if (key == 'kind') value = value.replaceAll('\n', ',');
      if (key == 'wordCount' && value.isNotEmpty) value = _plan({'action': 'wordCount', 'value': value})['label'];
      if (value.isNotEmpty || !details) book[key] = value;
    } on FormatException {
      // A malformed optional field must not discard the book or its URL.
      if (!details) book[key] = '';
    }
  }
  if (details && scope.source['bookSourceType'] == 3) {
    final urls = <String>{};
    final links = _value(row, rules['downloadUrls'], scope, stringList: true);
    for (final raw in links.split('\n')) {
      if (raw.trim().isEmpty) continue;
      try {
        final (:url, :type) = webFileTarget(raw, scope.base);
        urls.add(type == null ? url.toString() : '$url,{"type":"$type"}');
      } on FormatException {
        // Skip an invalid mirror without losing usable downloads from the same book.
      }
    }
    if (urls.isEmpty) throw const FormatException('下载链接为空');
    book.remove('tocUrl');
    book['downloadUrls'] = urls.toList();
  } else {
    final link = details ? 'tocUrl' : 'bookUrl';
    final url = read(link);
    book[link] = url.isEmpty ? scope.base.toString() : url;
  }
  if (scope.values.isNotEmpty) {
    final variables = {..._map(book['variable']), ...scope.values}..removeWhere((_, value) => value == null);
    book['variable'] = jsonEncode(variables);
  }
  return book;
}

Map _bookDetails(Map source, Map book, Uri base, dynamic root) {
  final rules = _map(source['ruleBookInfo']);
  final row = _select(root, rules['init'] ?? '').firstOrNull ?? root;
  final initial = book['lastCheckTime'] == null ||
      book['totalChapterNum'] == 0 && book['tocUrl'] == '' && book['readConfig'] == null;
  return _bookFields(row, rules, _Rules(source, base, book: {...book}, initialBook: initial), details: true);
}

Future<List<Map>> onlineResults(
  Map source,
  String path, {
  String key = '',
  int page = 1,
  bool explore = false,
  bool firstOnly = false,
}) async {
  final (base, body) = await sourceDocument(path, source: source, key: key, page: page, template: true);
  return evaluateSource(source, (source) {
    final root = _document(body);
    final origin = {
      'origin': source['bookSourceUrl'], 'originName': source['bookSourceName'],
      if (explore) 'fromExplore': true,
    };
    final String pattern = source['bookUrlPattern'] ?? '';
    List<Map> detail() {
      final book = _bookDetails(source, {...origin, 'bookUrl': base.toString()}, base, root);
      return [if (book['name'].isNotEmpty) book];
    }
    if (!explore && pattern.isNotEmpty && matchesBookUrl(pattern, base.toString())) return detail();
    final discovery = explore ? _map(source['ruleExplore']) : const {};
    final rules = (discovery['bookList'] ?? '').trim().isEmpty ? _map(source['ruleSearch']) : discovery;
    final String expression = rules['bookList'] ?? '';
    final scope = _Rules(source, base);
    final items = expression.isEmpty ? const [] : _listItems(body, root, scope, expression);
    if (items.isEmpty && pattern.isEmpty) return detail();
    final books = <String, Map>{};
    final shared = scope.values;
    for (final item in items) {
      scope.book = {...origin};
      scope.values = {...shared};
      final book = _bookFields(item, rules, scope, details: false);
      if (book['name'].isEmpty) continue;
      books.putIfAbsent(book['bookUrl'], () => book);
      if (firstOnly) break;
    }
    final rows = books.values.toList();
    return expression.startsWith('-') ? rows.reversed.toList() : rows;
  });
}

Future<Map> onlineDetails(Map source, Map book) async {
  source = _linkedBookSource(source, book);
  final (base, body) = await sourceDocument(book['bookUrl'], source: source);
  return evaluateSource(source, (source) => _bookDetails(source, book, base, _document(body)));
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
  String? titleRule,
}) async {
  final error = chapter == null ? '目录翻页重复或过多' : '正文翻页重复或过多';
  final result = <T>[];
  final pages = [first];
  final stop = nextChapter == null ? null : chapterUri({'tocUrl': first}, {'url': nextChapter})?.toString();
  final seen = <String>{};
  final resolved = <String>[];
  var indexed = false;
  for (var i = 0; i < pages.length; i++) {
    final path = pages[i];
    if (i != 0 && path == stop) break;
    if (!seen.add(path)) throw FormatException(error);
    final (base, body) = await sourceDocument(path, source: source);
    if (i != 0 && base.toString() == stop) break;
    if (base.toString() != path && !seen.add(base.toString())) throw FormatException(error);
    resolved.add(base.toString());
    final follow = !indexed && nextRule != null && nextRule.isNotEmpty;
    final (items, links, title, variable, bookVariable) = await evaluateSource(source, (input) {
      final context = _Rules(input, base, book: book, chapter: chapter, nextChapter: nextChapter);
      final root = _document(body);
      if (i == 0 && chapter != null && titleRule != null && titleRule.trim().isNotEmpty) {
        final before = {...chapter}, values = {...context.values};
        final originalBook = context.book;
        try {
          final title = _value(root, titleRule, context);
          if (title.trim().isNotEmpty && utf8.encode(title).length <= 4096) chapter['title'] = title;
        } on ScriptRequest {
          rethrow;
        } on ScriptDictionary {
          rethrow;
        } on Exception {
          // An optional title rule can run @put before failing. Do not leak
          // those partially written values to content or subsequent pages.
          chapter..clear()..addAll(before);
          context.values = values;
          context.book = originalBook;
        }
      }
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
      return (items, next, chapter?['title'], chapter?['variable'], context.book?['variable']);
    });
    if (chapter != null) {
      chapter['title'] = title;
      if (variable != null) chapter['variable'] = variable;
    }
    if (book != null && bookVariable != null) book['variable'] = bookVariable;
    result.addAll(items);
    if (links.isNotEmpty) {
      final plan = _plan({
        'action': 'pages',
        'kind': chapter == null ? 'directory' : 'chapter',
        'seen': resolved,
        'links': links.toList(),
        'nextChapter': ?stop,
      });
      indexed = plan['fanOut'];
      pages.addAll((plan['links'] as List).cast<String>());
    }
  }
  return result;
}

// Only updates of an existing book run preUpdateJs. New searches and source changes skip it.
Future<Map> prepareDirectory(Map source, Map book, {void Function(String value)? onSourceVariable}) async {
  final String url = book['tocUrl'] ?? '';
  if (url.trim().isEmpty) return onlineDetails(source, book);
  final String script = _map(source['ruleToc'])['preUpdateJs'] ?? '';
  if (script.trim().isEmpty) return book;
  const wrapper = r'''
    let action, variable, index = 0;
    const updates = result;
    globalThis.result = null;
    source.setVariable = value => {
      variable = source.variable = value == null ? '' : String(value);
    };
    function update(kind) {
      const ready = updates[index++];
      if (ready && ready.kind === kind) {
        Object.assign(book, ready.fields);
        return;
      }
      action = kind;
      throw new Error('Waiting for book details');
    }
    globalThis.java = Object.freeze({...java,
      refreshTocUrl() { update('refresh'); },
      reGetBook() { update('search'); }
    });
    try { eval(src); } catch (error) { if (!action) throw error; }
    [action, book.bookUrl, book.tocUrl, variable, book.variable]
  ''';
  // Reuse cached replies across updates so JS can read refreshed fields synchronously.
  final updates = <Map>[];
  var current = book;
  String? variable;
  await evaluateSource(source, (input) {
    final scope = _Rules(input, sourceUri(book['bookUrl']), book: book);
    final result = scope.run(wrapper, updates, src: script);
    return (result, scope.values);
  }, replay: (output) async {
    final (result, changes) = output;
    if (result is! List || result.length != 5 || result[2] is! String) {
      throw const FormatException('更新前脚本返回的目录地址无效');
    }
    if (result[1] != book['bookUrl']) throw const FormatException('书籍地址已变更，请先换源');
    if (result[3] != null && (result[3] is! String || utf8.encode(result[3]).length > 65536)) {
      throw const FormatException('书源变量超出限制');
    }
    variable = result[3];
    final runtime = variable == null ? source : {...source, #variable: variable};
    if (result[4] != current['variable'] || changes.isNotEmpty) {
      if (result[4] != null && result[4] is! String) throw const FormatException('书籍变量无效');
      final values = {..._map(result[4]), ...changes}..removeWhere((_, value) => value == null);
      final encoded = jsonEncode(values);
      if (utf8.encode(encoded).length > 1024 * 1024) throw const FormatException('书籍变量超出限制');
      current = {...current, 'variable': encoded};
    }
    if (result.first == null) {
      if (result[2] != current['tocUrl']) current = {...current, 'tocUrl': scriptUri(result[2], source).toString()};
      return false;
    }
    if (updates.length >= 2 || !const {'search', 'refresh'}.contains(result.first)) {
      throw const FormatException('更新前脚本重复刷新目录');
    }
    if (result.first == 'search') {
      final String search = source['searchUrl'] ?? '';
      if (search.trim().isEmpty) throw const FormatException('未设置搜索地址');
      final matches = await onlineResults(runtime, search, key: book['name']);
      final found = matches.where((row) => row['name'] == book['name'] && row['author'] == book['author']).firstOrNull;
      if (found == null) throw const FormatException('未搜索到同名同作者书籍');
      if (found['bookUrl'] != book['bookUrl']) throw const FormatException('书籍地址已变更，请先换源');
      if (found['variable'] != null) {
        current = {...current, 'variable': jsonEncode({..._map(current['variable']), ..._map(found['variable'])})};
      }
    }
    current = await onlineDetails(runtime, current);
    updates.add({'kind': result.first, 'fields': current});
    return true;
  });
  // A source's JS can adjust only this directory request. It cannot write user preferences or credentials.
  if (variable != null) onSourceVariable?.call(variable!);
  return current;
}

Future<void> _formatTitles(String script, List<Map> rows) async {
  // One bounded VM preserves gInt across the final, deduplicated list.
  const wrapper = r'''
    let gInt = 0;
    result.map((chapter, i) => {
      let index = i + 1, title = chapter.title;
      try {
        const updates = Object.create(null);
        bindVariables(chapter, updates, false);
        const value = eval(src);
        return [value == null ? null : String(value), updates];
      } catch (_) { return null; }
    })
  ''';
  try {
    final titles = await evaluateSource(const {}, (_) {
      try {
        return sourceScript(wrapper, {
          'src': script,
          'result': [for (final row in rows) _chapterData(row, null)],
        });
      } on ScriptRequest {
        throw const FormatException('格式化标题不能发起网络请求');
      }
    });
    if (titles is! List || titles.length != rows.length) throw const FormatException('格式化标题失败');
    for (final (i, item) in titles.indexed) {
      if (item case [final title, final Map changes]) {
        if (changes.isNotEmpty) {
          if (changes.length > 128 || changes.values.any((value) => value != null && value is! String)) continue;
          final values = {..._map(rows[i]['variable']), ...changes}..removeWhere((_, value) => value == null);
          final data = jsonEncode(values);
          if (values.length > 128 || utf8.encode(data).length > 65536) continue;
          rows[i]['variable'] = data;
        }
        if (title is String && title.trim().isNotEmpty && utf8.encode(title).length <= 4096) rows[i]['title'] = title;
      }
    }
  } on Exception catch (error, stack) {
    diagnostics.record('格式化标题', error, stack);
  }
}

// List and URL imports may save a file source before a file is selected in the reader.
Future<List<Map>> shelfDirectory(Map source, Map book) async {
  if (source['bookSourceType'] != 3) return onlineDirectory(source, book);
  if (book['downloadUrls'] case final List urls when urls.isNotEmpty) return const [];
  throw const FormatException('下载链接为空');
}

Future<List<Map>> onlineDirectory(Map source, Map book) async {
  source = _linkedBookSource(source, book);
  if (source['bookSourceType'] == 3) throw const FormatException('请在书籍详情中选择要导入的文件');
  final rules = _map(source['ruleToc']);
  final String list = rules['chapterList'] ?? '';
  final reverse = list.startsWith('-');
  if (list.isEmpty) throw const FormatException('未设置 chapterList 规则');
  final chapters = await _readPages<Map>(source, book['tocUrl'], rules['nextTocUrl'], (body, root, context) {
    final rows = <Map>[];
    final elements = _listItems(body, root, context, list);
    final shared = context.values;
    if (shared.isNotEmpty) context.putBook(shared);
    for (final (index, element) in elements.indexed) {
      // Each row gets its own variable map. Keep one script time budget for the whole page.
      final item = _chapterData({'baseUrl': context.base.toString()}, context.book);
      context.chapter = item;
      context.values = {};
      String field(String name, [String? key]) => _field(element, rules[name], context.base, key ?? name, context);
      bool flag(String name) =>
          !const {'', '0', 'false', 'no', 'not', 'null'}.contains(field(name).trim().toLowerCase());
      item['title'] = field('chapterName');
      item['url'] = field('chapterUrl', 'url');
      item['tag'] = field('updateTime');
      item['isVolume'] = flag('isVolume');
      if (item['url'].isEmpty) {
        item['url'] = item['isVolume']
            ? context.base.replace(fragment: 'volume-$index').toString()
            : context.base.toString();
      }
      if (item['title'].isEmpty) continue;
      item['isVip'] = flag('isVip');
      item['isPay'] = flag('isPay');
      rows.add({
        for (final field in ['title', 'url', 'tag', 'baseUrl']) field: item[field],
        'variable': ?item['variable'],
        'volume': item['isVolume'], 'vip': item['isVip'], 'pay': item['isPay'],
      });
    }
    context.chapter = null;
    context.values = shared;
    return rows;
  }, book: {...book});
  if (chapters.isEmpty) throw const FormatException('未找到章节');
  // Match the original directory's last-occurrence ordering across page boundaries.
  final seen = <String>{};
  final distinct = (reverse ? chapters : chapters.reversed).where((item) => seen.add(item['url'])).toList();
  final rows = book['reverseToc'] == true ? distinct : distinct.reversed.toList();
  // A new preview already has the requested order. On refresh the database
  // applies the saved reversal when it publishes these rows.
  var display = rows;
  try {
    final config = book['readConfig'];
    final decoded = config is String && config.isNotEmpty ? jsonDecode(config) : config;
    if (book['reverseToc'] != true && decoded is Map && decoded['reverseToc'] == true) {
      display = rows.reversed.toList();
    }
  } on FormatException {
    // Legacy books can have a malformed or absent reading configuration.
  }
  for (final (i, row) in display.indexed) {
    row['index'] = i;
    row['bookUrl'] = book['bookUrl'] ?? '';
  }
  final String format = rules['formatJs'] ?? '';
  if (format.trim().isNotEmpty) await _formatTitles(format, display);
  return rows;
}

String _imageSource(Element tag) {
  for (final key in ['data-src', 'src']) {
    final value = tag.attributes[key];
    if (value != null && value.trim().isNotEmpty) return value;
  }
  return tag.attributes.entries.where((e) => e.key.toString().startsWith('data-')).firstOrNull?.value ?? '';
}

(String, List<String>) _chapterHtml(String value, Uri base) {
  final images = <String>[];
  if (value.contains(RegExp(r'<(?:img|script|style|noscript)\b', caseSensitive: false))) {
    final part = html.parseFragment(value);
    for (final hidden in part.querySelectorAll('script,style,noscript')) {
      hidden.remove();
    }
    for (final tag in part.querySelectorAll('img')) {
      try {
        final url = sourceUri(_imageSource(tag), base).toString();
        if (url.length <= 8192 && images.length < 2048) {
          images.add(url);
          tag.attributes..clear()..['src'] = url;
          continue;
        }
      } on FormatException {
        // A broken illustration must not discard the rest of the chapter.
      }
      tag.replaceWith(Text(tag.attributes['alt'] ?? ''));
    }
    value = part.outerHtml;
  }
  final String text = value.contains(RegExp(r'[<&\n\r\u2009\u200c\u200d]'))
      ? _plan({'action': 'chapterHtml', 'value': value})['text'] : value;
  return (text, images);
}

List<String> mediaLinks(String value, Uri base, bool audio) {
  final tags = html.parseFragment(value).querySelectorAll(audio ? 'audio[src],source[src]' : 'img');
  final raw = tags.isEmpty
      ? const LineSplitter().convert(value)
      : tags.map(_imageSource);
  return [
    for (final item in raw)
      if (item.trim().isNotEmpty) sourceUri(item, base).toString(),
  ];
}

bool virtualVolume(Map row) {
  if (row['isVolume'] != 1 && row['isVolume'] != true && row['volume'] != true) return false;
  final String url = row['url'] ?? '';
  final String title = row['rawTitle'] ?? row['title'] ?? '';
  return url.isEmpty || (title.isNotEmpty && url.startsWith(title)) || RegExp(r'#volume-\d+$').hasMatch(url);
}

class _ChapterRules {
  _ChapterRules(Map source, Map row, Map? book)
      : chapter = _chapterData(row, book),
        book = book == null ? null : {...book},
        address = chapterUri({'origin': source['bookSourceUrl'], ...?book}, row) ??
            (throw const FormatException('章节地址无效')),
        _title = row['rawTitle'] ?? row['title'] ?? '',
        _variable = row['variable'],
        _bookVariable = book?['variable'];

  final Map chapter;
  final Map? book;
  final Uri address;
  final String _title;
  final String? _variable, _bookVariable;

  Map<String, String?>? get changes {
    if (chapter['title'] == _title && chapter['variable'] == _variable && book?['variable'] == _bookVariable) {
      return null;
    }
    return {
      'previousTitle': _title, 'previousVariable': _variable,
      'title': chapter['title'], 'variable': chapter['variable'],
      if (book?['variable'] != _bookVariable) ...{
        'previousBookVariable': _bookVariable, 'bookVariable': book?['variable'],
      },
    };
  }

  Future<String> replace(Map source, String? rule, String text, String? next) async {
    if (rule == null || rule.isEmpty) return text;
    final trimmed = text.split('\n').map((line) => line.trim()).join('\n');
    final (result, variable, bookVariable) = await evaluateSource(source, (input) {
      final context = _Rules(input, address, book: book, chapter: chapter, nextChapter: next);
      final result = _value(trimmed, rule, context);
      return (result, chapter['variable'], context.book?['variable']);
    });
    if (variable != null) chapter['variable'] = variable;
    if (bookVariable != null) book?['variable'] = bookVariable;
    return result;
  }
}

Future<List<String>> onlineMedia(
  Map source, Map chapter, {
  required bool audio,
  String? nextChapter,
  Map? book,
  void Function(Map<String, String?>)? onChanges,
  void Function()? onResolved,
}) async {
  source = _linkedBookSource(source, book);
  final rules = _map(source['ruleContent']);
  if (virtualVolume(chapter)) return [];
  final state = _ChapterRules(source, chapter, book);
  final url = state.address.toString();
  if ((rules['content'] ?? '').isEmpty) return [url];
  var links = await _readPages<String>(
    source,
    url,
    rules['nextContentUrl'],
    (_, root, context) {
      final value = _value(root, rules['content'], context);
      return mediaLinks(value, context.base, audio);
    },
    book: state.book,
    chapter: state.chapter,
    nextChapter: nextChapter,
    titleRule: rules['title'],
  );
  if ((rules['replaceRegex'] ?? '').isNotEmpty) {
    final lines = audio ? links : links.map((link) => '<img src="$link">');
    final result = await state.replace(source, rules['replaceRegex'], lines.join('\n'), nextChapter);
    links = mediaLinks(result, state.address, audio);
  }
  if (links.isEmpty && (audio || !state.chapter['isVolume'])) {
    throw FormatException(audio ? '没有可播放的音频' : '没有可阅读的图片');
  }
  if (links.isNotEmpty) onResolved?.call();
  if (state.changes case final changes?) onChanges?.call(changes);
  return links;
}

Future<String> onlineChapter(Map source, Map chapter, String? nextChapter, {Map? book}) async =>
    (await onlineChapterPage(source, chapter, nextChapter, book: book)).text;

Future<ChapterContent> onlineChapterPage(Map source, Map chapter, String? nextChapter, {Map? book}) async {
  source = _linkedBookSource(source, book);
  final rules = _map(source['ruleContent']);
  if (virtualVolume(chapter)) return ChapterContent(chapter['tag'] ?? '');
  if ((rules['content'] ?? '').isEmpty) return ChapterContent(chapter['url']);
  final state = _ChapterRules(source, chapter, book);
  final pages = await _readPages<(String, List<String>)>(
    source,
    state.address.toString(),
    rules['nextContentUrl'],
    (_, root, context) => [_chapterHtml(_value(root, rules['content'], context), context.base)],
    book: state.book,
    chapter: state.chapter,
    nextChapter: nextChapter,
    titleRule: rules['title'],
  );
  final imageTag = RegExp(r'<img src="([^"<>]+)">');
  var filtered = pages.map((part) => part.$1).join('\n');
  final String? replace = rules['replaceRegex'];
  if (replace != null && replace.isNotEmpty) {
    // The full-chapter rule sees trimmed lines, even when a source escaped the indentation twice.
    final input = filtered.splitMapJoin(imageTag, onNonMatch: normalizeOnlineSpaces);
    filtered = await state.replace(source, replace, input, nextChapter);
  }
  final available = {for (final part in pages) ...part.$2};
  final images = <String>[];
  final anchors = <int>[];
  // Rules may return escaped indentation after HTML decoding. Only clean the
  // text between illustrations, so URLs and UTF-16 positions stay intact.
  final body = StringBuffer();
  var start = 0;
  if (available.isNotEmpty) {
    for (final match in imageTag.allMatches(filtered)) {
      final link = match[1]!;
      if (!available.contains(link)) continue;
      if (images.length >= 2048) throw const FormatException('章节插图过多');
      body.write(normalizeOnlineSpaces(filtered.substring(start, match.start)));
      images.add(link);
      anchors.add(body.length);
      start = match.end;
    }
  }
  body.write(normalizeOnlineSpaces(filtered.substring(start)));
  final plain = body.toString();
  if (plain.trim().isEmpty && images.isEmpty && !state.chapter['isVolume']) {
    throw const FormatException('未找到正文');
  }
  return ChapterContent(plain, images, anchors, state.changes);
}

// Stored in the existing RSS content field so backups, favorites and source
// exports remain compatible with the Android database schema.
const videoPrefix = '@video:';

String? videoRule(Map? source) {
  final value = source?['ruleContent'];
  return value is String && value.startsWith(videoPrefix) ? value.substring(videoPrefix.length).trim() : null;
}

bool directVideo(Uri uri) => RegExp(r'\.(mp4|webm|m4v|m3u8|mpd)$', caseSensitive: false).hasMatch(uri.path);

bool singleRss(Map source) => source['singleUrl'] == 1 || source['singleUrl'] == true;
final _rssOptions = RegExp(r',\s*\{');

bool rssResourceAllowed(Map source, Uri target) {
  if (!{'https', 'http'}.contains(target.scheme) || target.host.isEmpty || target.userInfo.isNotEmpty) return false;
  if (source[#rssFilter] != true) return true;
  return _plan({
    'action': 'rssResource', 'url': target.toString(),
    'blacklist': source['contentBlacklist'], 'whitelist': source['contentWhitelist'],
  })['allowed'] == true;
}

// Only the static User-Agent may be shared with a page renderer.
String sourceWebUserAgent(Map? source) {
  String agent = sourceUserAgent;
  try {
    final headers = _map(source?['header']);
    for (final entry in headers.entries) {
      if (entry.key.toString().toLowerCase() != 'user-agent' || entry.value is! String) continue;
      final String value = entry.value;
      if (value.trim().isNotEmpty && value.length <= 8192 && !value.contains(RegExp(r'[^\x20-\x7e]'))) agent = value;
    }
  } catch (_) {
    // Dynamic source headers do not execute in the page renderer.
  }
  return agent;
}

// Web navigation and article images never inherit source cookies or login headers.
Map rssWebSource(Map? source) {
  final String deny = source?['contentBlacklist'] ?? '', allow = source?['contentWhitelist'] ?? '';
  return {
    'header': {'User-Agent': sourceWebUserAgent(source)},
    'sourceUrl': source?['sourceUrl'], 'concurrentRate': source?['concurrentRate'],
    if (deny.trim().isNotEmpty || allow.trim().isNotEmpty) ...{
      #rssFilter: true, 'contentBlacklist': deny, 'contentWhitelist': allow,
    },
  };
}

Future<({Uri base, String title, String body})> rssWebDocument(Uri target, Map request) async {
  final (base, body) = await sourceDocument(target.toString(), source: request);
  if (body.trim().isEmpty) throw const FormatException('网页内容为空');
  final title = await Isolate.run(() => html.parse(body).querySelector('title')?.text.trim() ?? '');
  return (base: base, title: title, body: body);
}

Future<bool> rssBlocksNavigation(Map? source, Uri target) async {
  final String rule = (source?['shouldOverrideUrlLoading'] ?? '').trim();
  if (source == null || rule.isEmpty) return false;
  final input = scriptSource(source);
  final String library = source['jsLib'] ?? '';
  // Evaluate only a local predicate. No WebView bridge, cookies, or request replays.
  return Isolate.run(() {
    try {
      final result = sourceScript(rule, {
        'baseUrl': input['sourceUrl'], 'source': input, 'result': target.toString(),
      }, library: 'globalThis.url = result;\n$library');
      return !{'', 'null', 'false', 'no', 'not', '0'}.contains(result.toString().trim().toLowerCase());
    } on Exception {
      return false;
    }
  });
}

// Keep the request description out of article links, browsing history and sharing.
(Map, String) rssSinglePage(Map source, String request) {
  final offset = request.indexOf(_rssOptions);
  if (offset < 0) return (source, request);
  return ({...source, #rssRequest: request}, request.substring(0, offset));
}

Map<String, String> rssCategories(Map source) {
  final String origin = source['sourceUrl'];
  String value = (source['sortUrl'] ?? '').trim();
  if (_script.matchAsPrefix(value) != null) {
    final result = _Rules(source, Uri.parse(origin)).apply('', value, list: false);
    value = result == null ? '' : (result is String ? result : jsonEncode(result)).trim();
    if (_script.matchAsPrefix(value) != null) throw const FormatException('无效的订阅分类');
  }
  final bare = value.startsWith(RegExp(r'^https?://', caseSensitive: false)) ||
      (!value.startsWith('[') && !value.contains('::'));
  final categories = bare ? <String, String>{} : sourceCategories({'sortUrl': value}, true)
    ..removeWhere((_, url) => url.trim().isEmpty);
  if (!singleRss(source)) return categories.isEmpty ? {'': origin} : categories;
  final target = categories.values.firstOrNull ?? (bare && value.isNotEmpty ? value : origin);
  final offset = target.indexOf(_rssOptions);
  final url = sourceUrlRule(offset < 0 ? target : target.substring(0, offset), source, '', 1);
  final resolved = sourceUri(url, Uri.tryParse(origin)).toString();
  return {'': offset < 0 ? resolved : resolved + target.substring(offset)};
}

// Dynamic categories can require requests. Keep their results local to the
// subscription screen so private source variables never reach a disk cache.
class RssCategoriesCache {
  final _entries = <String, (Object?, String, String?, Map<String, String>)>{};

  Future<Map<String, String>> load(Map source, {bool refresh = false}) async {
    final String origin = source['sourceUrl'];
    final String rule = (source['sortUrl'] ?? '').trim();
    if (singleRss(source) || _script.matchAsPrefix(rule) == null) {
      _entries.remove(origin);
      return evaluateSource(source, rssCategories);
    }
    final previous = _entries.remove(origin);
    final revision = source['lastUpdateTime'];
    final String? variable = source[#variable];
    if (!refresh && previous != null && previous.$1 == revision && previous.$2 == rule && previous.$3 == variable) {
      _entries[origin] = previous;
      return previous.$4;
    }
    final tabs = await evaluateSource(source, rssCategories);
    if (_entries.length >= 32) _entries.remove(_entries.keys.first);
    _entries[origin] = (revision, rule, variable, tabs);
    return tabs;
  }
}

String? _articleVariables(_Rules rules) {
  if (rules.values.isEmpty) return null;
  final values = {...rules.values}..removeWhere((key, value) => value == null);
  return jsonEncode(values);
}

Future<({String content, String? variable})> articlePage(Map source, Map article) async {
  final video = videoRule(source);
  if (video == '') {
    return (content: sourceUri(article['link']).toString(), variable: article['variable'] as String?);
  }
  final String? request = source[#rssRequest];
  final (base, body) = await sourceDocument(request ?? article['link'], source: source, template: request != null);
  if (request != null && (source['ruleContent'] ?? '').trim().isEmpty) {
    return (content: body, variable: article['variable'] as String?);
  }
  return evaluateSource(source, (input) {
    final rules = _Rules(input, base, article: article);
    if (article['variable'] case final String saved when saved.trim().isNotEmpty) {
      if (utf8.encode(saved).length > 65536) throw const FormatException('文章变量超出限制');
      final stored = _map(saved);
      if (stored.length > 128 || stored.values.any((value) => value is! String)) {
        throw const FormatException('文章变量无效');
      }
      rules.values = Map<String, String?>.from(stored);
    }
    var content = _value(_document(body), video ?? input['ruleContent'], rules);
    if (video != null) {
      if (content.trim().isEmpty) throw const FormatException('未找到视频链接');
      content = sourceUri(const LineSplitter().convert(content.trim()).first, base).toString();
    }
    return (content: content, variable: _articleVariables(rules));
  });
}

Future<String> articleText(Map source, Map article) async => (await articlePage(source, article)).content;

List<Map> _rssRows(List rows, _Rules context) {
  final source = context.source;
  final String expression = source['ruleArticles'];
  final shared = context.values;
  final article = context.article!;
  final results = <Map>[];
  for (final row in rows) {
    context.values = {...shared};
    article
      ..clear()
      ..addAll(<String, dynamic>{'origin': '', 'sort': '', 'title': '', 'link': '', 'group': '默认分组', 'read': false});
    for (final (key, rule) in const [
      ('title', 'ruleTitle'), ('pubDate', 'rulePubDate'), ('description', 'ruleDescription'),
      ('image', 'ruleImage'), ('link', 'ruleLink'),
    ]) {
      if (context.values.isNotEmpty) article['variable'] = _articleVariables(context);
      if (key == 'description' && (source[rule] ?? '').trim().isEmpty) continue;
      article[key] = _value(row, source[rule], context, first: key == 'link' || key == 'image');
    }
    results.add({...article, 'variable': _articleVariables(context)});
  }
  context.values = shared;
  article.clear();
  return expression.startsWith('-') ? results.reversed.toList() : results;
}

String? _rssLink(String? address, Uri base) {
  if (address == null || address.trim().isEmpty) return null;
  try {
    return sourceUri(address, base).toString();
  } on FormatException {
    // Skip one unsafe or broken item without losing the rest of the feed.
    return null;
  }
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
    final context = _Rules(source, base, article: <String, dynamic>{});
    final String list = source['ruleArticles'] ?? '';
    final custom = list.trim().isNotEmpty;
    final root = custom || (rule.isNotEmpty && !numbered) ? _document(body) : null;
    final elements = custom ? _listItems(body, root, context, list) : null;
    // The Android parser resolves pagination before cloning variables into each item.
    final follow = rule.isEmpty || numbered ? '' : _value(root, rule, context);
    final rows = elements == null ? parseFeed(body) : _rssRows(elements, context);
    final items = <Map>[];
    for (final row in rows) {
      final video = _rssLink(row.remove('video'), base);
      final link = _rssLink(row['link'], base) ?? video;
      if (link == null || (row['title'] ?? '').trim().isEmpty) continue;
      if (video != null) {
        final body = articleBody(row);
        if (!RegExp(r'<video\b', caseSensitive: false).hasMatch(body)) {
          final src = const HtmlEscape(HtmlEscapeMode.attribute).convert(video);
          row['content'] = '<video controls src="$src"></video>$body';
        }
      }
      items.add({
        ...row,
        'link': link,
        'image': _rssLink(row['image'], base),
        'group': (row['group'] ?? '').trim().isEmpty ? '默认分组' : row['group'],
        'origin': source['sourceUrl'],
        'sort': category,
        'read': false,
      });
    }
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
            for (final link in const LineSplitter().convert(follow))
              if (_rssLink(link, base) case final String target) target,
        ],
      });
      next = (plan['links'] as List).firstOrNull;
    }
    return (items: items, next: next, url: current);
  });
}

String debugKeyword(Map source, [String fallback = '我的']) {
  try {
    final value = _map(source['ruleSearch'])['checkKeyWord'];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  } on FormatException {
    return fallback;
  }
  return fallback;
}

String sourceTimeLog(int ms, String text) {
  String two(int value) => (value % 60).toString().padLeft(2, '0');
  return '[${two(ms ~/ 60000)}:${two(ms ~/ 1000)}.${(ms % 1000).toString().padLeft(3, '0')}] $text';
}

Future<List<String>> checkSource(Map source, bool rss, Map options, bool Function() active,
    {void Function(String)? step}) async {
  if (!active()) return const [];
  if (rss) {
    final first = (await evaluateSource(source, rssCategories)).entries.first;
    if (!active()) return const [];
    if (singleRss(source)) {
      await sourceDocument(first.value, source: source, template: first.value.contains(_rssOptions));
    } else if ((await subscribe(source, first.key, first.value)).isEmpty) {
      throw const FormatException('没有文章');
    }
    return const [];
  }
  final issues = <String>[];
  Future<void> probe(String url, {required bool search}) async {
    final label = search ? '搜索' : '发现';
    if (url.trim().isEmpty) {
      issues.add(search ? '搜索链接规则为空' : '发现规则为空');
      return;
    }
    step?.call('校验$label');
    final hits = search
        ? await onlineResults(source, url, key: debugKeyword(source, options['keyword'] ?? '我的'))
        : await onlineResults(source, url, explore: true);
    if (hits.isEmpty) {
      issues.add('$label失效');
      return;
    }
    try {
      await _checkBook(source, hits.first, options, active, step);
    } on FormatException catch (error) {
      switch (error.message) {
        case '未找到章节' || '未找到可读章节':
          issues.add('$label目录失效');
        case '未找到正文' || '没有可播放的音频' || '没有可阅读的图片':
          issues.add('$label正文失效');
        default:
          rethrow;
      }
    }
  }
  if (options['search'] == true) await probe(source['searchUrl'] ?? '', search: true);
  final String explore = source['exploreUrl'] ?? '';
  if (options['discover'] == true && explore.trim().isNotEmpty && active()) {
    final rows = await evaluateSource(source, _categoryRows);
    final path = rows.map((row) => row['url']).whereType<String>().where((v) => v.trim().isNotEmpty).firstOrNull;
    if (active()) await probe(path ?? '', search: false);
  }
  return issues;
}

(Map, String)? _firstChapter(List<Map> chapters) {
  final readable = chapters.where((row) => !virtualVolume(row)).take(2).toList();
  return readable.isEmpty ? null : (readable.first, readable.last['url'] as String);
}

Future<void> _checkBook(Map source, Map book, Map options, bool Function() active, void Function(String)? step) async {
  if (options['info'] != true || !active()) return;
  step?.call('校验详情');
  final details = (book['tocUrl'] ?? '').isEmpty ? await onlineDetails(source, book) : book;
  if (options['chapters'] != true || source['bookSourceType'] == 3 || !active()) return;
  step?.call('校验目录');
  final (chapter, next) = _firstChapter(await onlineDirectory(source, details)) ??
      (throw const FormatException('未找到可读章节'));
  if (options['content'] != true || !active()) return;
  step?.call('校验正文');
  final type = source['bookSourceType'];
  if (type == 1 || type == 2) {
    await onlineMedia(source, chapter, audio: type == 1, nextChapter: next, book: details);
  } else {
    await onlineChapter(source, chapter, next, book: details);
  }
}

enum DebugPage { search, book, toc, content, list }

// Keep only the first document of each stage, before parsing and pagination.
// The callback stays in the request zone, outside rule isolates and persistent logs.
class SourceDebugRun {
  final _requests = SourceRequestGroup();
  final pages = <DebugPage, String>{};
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _requests.cancel();
    pages.clear();
  }

  Future<T> _capture<T>(DebugPage? page, Future<T> Function() read, String Function(String) log) {
    if (_cancelled) throw const HttpException('请求已取消');
    if (page == null) return _requests.run(read);
    void record(String body) {
      if (_cancelled || pages.containsKey(page)) return;
      const limit = 32 * 1024;
      final text = log(body.length > limit ? body.substring(0, limit) : body);
      pages[page] = text.length < limit ? text : '${text.substring(0, limit)}\n\n数据太大，无法全部显示…';
    }
    return _requests.run(() => runZoned(read, zoneValues: {#debugDocument: record}));
  }
}

Stream<String> debugSource(Map source, bool rss, String term, {bool raw = false, SourceDebugRun? run}) async* {
  final logs = <String>[];
  await for (final line in _debugSource({...source, #debugLog: logs}, rss, term, raw, run)) {
    for (final message in logs) {
      yield message;
    }
    logs.clear();
    yield line;
  }
}

Stream<String> _debugSource(Map source, bool rss, String term, bool raw, SourceDebugRun? run) async* {
  final watch = Stopwatch()..start();
  String log(String text) => sourceTimeLog(watch.elapsedMilliseconds, text);
  Future<T> step<T>(DebugPage? page, Future<T> Function() read) =>
      run == null ? read() : run._capture(page, read, log);
  String excerpt(String body) => body.length > 8192 ? '${body.substring(0, 8192)}…' : body;
  final key = term.trim();
  if (rss) {
    final first = (await step(null, () => evaluateSource(source, rssCategories))).entries.first;
    final url = first.value;
    final single = singleRss(source);
    final address = url.split(_rssOptions).first;
    yield log(single ? '读取订阅网页 $address' : '读取订阅列表 $address');
    if (single && !raw && (source['ruleContent'] ?? '').trim().isNotEmpty) {
      final (input, link) = rssSinglePage(source, url);
      final article = {'origin': source['sourceUrl'], 'title': source['sourceName'], 'link': link};
      yield excerpt(await step(DebugPage.content, () => articleText(input, article)));
    } else if (raw || single) {
      final (_, body) = await step(single ? DebugPage.content : DebugPage.list,
          () => sourceDocument(url, source: source, template: !single || url.contains(_rssOptions)));
      yield excerpt(body);
    } else {
      final rows = await step(DebugPage.list, () => subscribe(source, first.key, url));
      yield log('共 ${rows.length} 篇文章');
      for (final row in rows.take(20)) {
        yield "${row['title']}\n${row['link']}";
      }
      if (rows.isEmpty) {
        yield log('⇒列表页解析成功，为空');
      } else if (videoRule(source) != null) {
        final video = await step(DebugPage.content, () => articleText(source, rows.first));
        yield log('视频地址已解析  ${sourceUri(video).host}');
      } else if ((source['ruleArticles'] ?? '').trim().isEmpty || (source['ruleDescription'] ?? '').trim().isNotEmpty) {
        yield log('⇒存在描述规则，不解析内容页');
      } else if ((source['ruleContent'] ?? '').isEmpty) {
        yield log('⇒内容规则为空，默认获取整个网页');
      } else {
        yield log('︾开始解析内容页');
        yield excerpt(await step(DebugPage.content, () => articleText(source, rows.first)));
        yield log('︽内容页解析完成');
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
    final stage = body ? DebugPage.content : toc ? DebugPage.toc : direct ? DebugPage.book : DebugPage.search;
    final (base, data) = await step(stage,
        () => sourceDocument(url, source: source, key: split > 0 ? '' : key, template: !direct));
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
      final rows = await step(DebugPage.search,
          () => onlineResults(source, url, explore: split > 0, key: split > 0 ? '' : key));
      yield log('找到 ${rows.length} 本书');
      for (final row in rows.take(10)) {
        yield "${row['name']}  ${row['author']}\n${row['bookUrl']}";
      }
      if (rows.isEmpty) return;
      book = rows.first;
    }
    if (!direct && (book['tocUrl'] ?? '').trim().isNotEmpty) {
      yield log('≡已获取目录链接,跳过详情页');
      final pages = run?.pages;
      if (pages != null && pages.containsKey(DebugPage.search)) pages[DebugPage.book] = pages[DebugPage.search]!;
    } else if (!toc) {
      yield log("详情 ${book['bookUrl']}");
      final hit = book;
      book = await step(DebugPage.book, () => onlineDetails(source, hit));
      yield "${book['name']}  ${book['author']}";
    }
    if (source['bookSourceType'] == 3) {
      yield log('文件类书源跳过解析目录');
      return;
    }
    yield log("目录 ${book['tocUrl']}");
    final details = book;
    final entries = await step(DebugPage.toc, () => onlineDirectory(source, details));
    yield log('共 ${entries.length} 章');
    for (final entry in entries.take(5)) {
      yield "${entry['title']}\n${entry['url']}";
    }
    final first = _firstChapter(entries);
    if (first == null) return;
    (row, next) = first;
  }
  yield log("正文 ${row['url']}");
  final type = source['bookSourceType'];
  if (type == 1 || type == 2) {
    final links = await step(DebugPage.content,
        () => onlineMedia(source, row, audio: type == 1, nextChapter: next, book: book));
    yield log('共 ${links.length} 个媒体地址');
    yield links.take(10).join('\n');
  } else {
    final content = await step(DebugPage.content, () => onlineChapter(source, row, next, book: book));
    yield log('正文长度 ${content.length}');
    yield excerpt(content);
  }
}
