import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

typedef Json = Map<String, dynamic>;

Uri? readEndpoint(String? url) {
  final uri = Uri.tryParse(url ?? '');
  if (uri != null && const ['http', 'https'].contains(uri.scheme) && uri.host.isNotEmpty &&
      uri.userInfo.isEmpty && uri.port > 0 && uri.port < 65535) {
    return uri.replace(path: uri.path.endsWith('/') ? uri.path : '${uri.path}/').resolve('./');
  }
  return null;
}

class Service {
  Service(this.base);
  final Uri base;
  static const _darkKey = 'funread_web_dark';
  final Json config = {
    'theme': web.window.localStorage.getItem(_darkKey) == '1' ? 6 : 0,
    'font': 0, 'fontSize': 18, 'readWidth': 800, 'infiniteLoading': false,
    'customFontName': '', 'jumpDuration': 1000, 'spacing': {'paragraph': 1, 'line': 0.8, 'letter': 0},
  };
  int day = 0;

  void setTheme(int theme) {
    config['theme'] = theme;
    if (theme != 6) day = theme;
    web.window.localStorage.setItem(_darkKey, theme == 6 ? '1' : '0');
  }

  Future<dynamic> request(String path, [Object? body]) async {
    final url = base.resolve(path);
    if (url.origin != base.origin) throw const FormatException('地址错误');
    final options = body == null ? web.RequestInit() : web.RequestInit(
      method: 'POST', body: jsonEncode(body).toJS,
      keepalive: path == 'saveReadConfig',
      headers: web.Headers()..set('Content-Type', 'application/json'),
    );
    final response = await web.window.fetch(url.toString().toJS, options).toDart.timeout(
      Duration(seconds: path == 'getReadConfig' ? 3 : 120));
    if (!response.ok) throw Exception('HTTP ${response.status}');
    final data = jsonDecode((await response.text().toDart).toDart);
    if (data is! Json || !data.containsKey('errorMsg') || !data.containsKey('isSuccess')) {
      throw const FormatException('后端返回内容格式错误');
    }
    if (data['isSuccess'] != true) {
      if (path == 'getReadConfig' && data['errorMsg'] == '没有配置') return null;
      if (path == 'getBookshelf' && data['errorMsg'] == '还没有添加小说') return [];
      throw Exception(data['errorMsg']);
    }
    if (!data.containsKey('data')) throw const FormatException('后端返回内容格式错误');
    return data['data'];
  }

  Future<void>? _settings;
  Future<void> loadSettings() => _settings ??= _loadSettings();

  Future<void> _loadSettings() async {
    final dynamic value;
    try {
      value = await request('getReadConfig');
    } catch (_) {
      _settings = null;
      rethrow;
    }
    if (value is String) {
      try {
        final settings = jsonDecode(value);
        if (settings is Json) {
          final spacing = settings.remove('spacing');
          if (spacing is Json) {
            final defaults = config['spacing'] as Json;
            for (final (key, min, max) in [('letter', 0, 1), ('line', .4, 2), ('paragraph', 0, 3)]) {
              final value = spacing[key];
              if (value is num) defaults[key] = value.clamp(min, max);
            }
          }
          settings.forEach((key, val) {
            final original = config[key];
            if (original == null || (original is int && val is int) ||
                (original is String && val is String) || (original is bool && val is bool)) {
              config[key] = val;
            }
          });
          config['theme'] = (config['theme'] as int).clamp(0, 6);
          config['fontSize'] = (config['fontSize'] as int).clamp(12, 48);
        }
      } on FormatException {
        // v1.3.1 keeps the defaults for an empty or malformed configuration.
      }
    }
    setTheme(config['theme']);
  }

  Uri socket(String path) => base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws', port: base.port + 1,
  ).resolve(path);

  // Retain just the last catalog, as the Vue reader does. Never share it across backends.
  String? _catalogUrl;
  List<Json> _catalog = const [];
  int _catalogRequest = 0;

  List<Json> cachedCatalog(String url) => _catalogUrl == url ? _catalog : const [];

  Future<List<Json>> fetchCatalog(String url) async {
    final requestId = ++_catalogRequest;
    final rows = (await request('getChapterList?url=$url') as List).cast<Json>();
    if (rows.any((row) => row['index'] is! int || row['title'] is! String)) {
      throw const FormatException('后端返回的章节目录格式错误');
    }
    if (requestId == _catalogRequest) {
      _catalogUrl = url;
      _catalog = rows;
    }
    return rows;
  }

  String cover(String url) => url.startsWith(base.toString())
      ? url : base.resolve('cover?path=${Uri.encodeComponent(url)}').toString();
}

final service = Service(readEndpoint(web.window.localStorage.getItem('remoteUrl')) ??
    Uri.parse('${web.window.location.origin}/'));

Json? readRecent() {
  const key = 'readingRecent';
  final stored = web.window.localStorage.getItem(key);
  if (stored == null) return null;
  try {
    final entry = jsonDecode(stored);
    if (entry is Json && entry['bookUrl'] is String && entry['name'] is String) return entry;
  } on FormatException {
    // Clear corrupt history as in BookShelf.vue.
  }
  web.window.localStorage.removeItem(key);
  return null;
}

void selectBook(Json book) {
  final recent = {
    'name': book['name'], 'author': book['author'], 'bookUrl': book['bookUrl'],
    'chapterIndex': book['durChapterIndex'] ?? book['chapterIndex'] ?? 0,
    'chapterPos': book['durChapterPos'] ?? book['chapterPos'] ?? 0,
    'isSeachBook': book['isSeachBook'] ?? book.containsKey('respondTime'),
  };
  final session = web.window.sessionStorage;
  session.setItem('bookName', '${recent['name']}');
  session.setItem('bookAuthor', '${recent['author']}');
  for (final key in ['bookUrl', 'chapterIndex', 'chapterPos', 'isSeachBook']) {
    session.setItem(key, '${recent[key]}');
  }
  web.window.localStorage.setItem('readingRecent', jsonEncode(recent));
}
