import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart' show Hmac, sha1;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

part 'speech_aliyun.dart';

const _storage = FlutterSecureStorage();

Uri loginOrigin(Map source) {
  final value = source['bookSourceUrl'] ?? source['sourceUrl'];
  final url = value is String ? Uri.tryParse(value) : null;
  if (url == null || url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
    throw const FormatException('登录需要 HTTPS 来源地址');
  }
  return Uri.parse(url.origin);
}

String _id(Map source) => source[#speechEngine] is int
    ? 'login.httpTts.${source[#speechEngine]}'
    : 'login.${base64Url.encode(utf8.encode(jsonEncode([source['bookSourceUrl'], source['sourceUrl']])))}';

/// Explicit HttpTTS logins live separately from books and feeds, including
/// those that use the same HTTPS endpoint. Never persist the speech template.
Map? speechLoginSource(Map engine) {
  if ((engine['loginUrl'] as String?)?.trim().isNotEmpty != true) return null;
  if (engine['id'] is! int || engine['lastUpdateTime'] is! int) throw const FormatException('请先保存朗读引擎');
  final String url = engine['url'];
  final base = url.split(RegExp(r',\s*\{')).first;
  final origin = loginOrigin({'sourceUrl': base});
  if (origin.authority.contains('%') || origin.authority.contains('{')) {
    throw const FormatException('登录需要固定的 HTTPS 服务地址');
  }
  return {
    #speechEngine: engine['id'], #session: true,
    'sourceName': engine['name'], 'sourceUrl': origin.origin,
    // A user-confirmed login header is independent of automatic cookie updates.
    'enabledCookieJar': true,
    for (final key in ['lastUpdateTime', 'loginUrl', 'loginUi', 'jsLib']) key: engine[key],
  };
}

String cookieHeader(String raw) {
  if (raw.isEmpty || raw.length > 8192 || raw.contains(RegExp(r'[^\x20-\x7e]'))) {
    throw const FormatException('Cookie 格式无效');
  }
  final pairs = <String>[];
  for (final part in raw.split(';')) {
    if (part.trim().isEmpty) continue;
    final split = part.indexOf('=');
    if (split < 1) throw const FormatException('Cookie 需要名称和值');
    final name = part.substring(0, split).trim();
    final value = part.substring(split + 1).trim();
    try {
      Cookie(name, value);
    } catch (_) {
      throw const FormatException('Cookie 格式无效');
    }
    pairs.add('$name=$value');
  }
  if (pairs.isEmpty) throw const FormatException('未获取到 Cookie');
  return pairs.join('; ');
}

// Serialize only the secure-storage operations for a source. Requests remain concurrent.
final _pending = <String, Future<void>>{};

Future<T> _withSession<T>(String id, Future<T> Function() action) async {
  final previous = _pending[id];
  final done = Completer<void>();
  _pending[id] = done.future;
  try {
    if (previous != null) await previous;
    return await action();
  } finally {
    if (identical(_pending[id], done.future)) _pending.remove(id);
    done.complete();
  }
}

typedef _CookieKey = ({String name, String path});
typedef _Jar = Map<_CookieKey, ({String value, int? expiry})>;
const _maximumAge = Duration(days: 7);

// A Set-Cookie without Expires or Max-Age lives only for this process.
// Object identity separates two explicit logins even in the same millisecond.
class _Login {
  _Login(this.revision, this.deadline);
  final int revision, deadline;
  _Jar temporary = {};
}

final _logins = <String, _Login>{};

Future<void> saveSession(Map source, String? raw) {
  final id = _id(source);
  return _withSession(id, () async {
    if (raw == null) {
      await _storage.delete(key: id);
    } else {
      final origin = loginOrigin(source);
      final revision = source['lastUpdateTime'] as int;
      final expires = DateTime.now().add(_maximumAge).millisecondsSinceEpoch;
      await _storage.write(key: id, value: jsonEncode([origin.origin, revision, expires, cookieHeader(raw)]));
    }
    _logins.remove(id);
  });
}

/// Remove only a session with the same revision. An edit/delete resolving
/// after a new login must not clear credentials for the replacement engine.
Future<void> clearSpeechLogin(Map engine) async {
  if (engine['id'] is! int || engine['lastUpdateTime'] is! int) return;
  final id = _id({#speechEngine: engine['id']});
  await _withSession(id, () async {
    final raw = await _storage.read(key: id);
    if (raw == null) return;
    if (jsonDecode(raw) case [_, int revision, _, _] when revision == engine['lastUpdateTime']) {
      await _storage.delete(key: id);
      _logins.remove(id);
    }
  });
}

bool canUseSession(Map source, Uri target) {
  if (target.scheme != 'https' || target.host.isEmpty || target.userInfo.isNotEmpty) {
    return false;
  }
  try {
    return sourcePolicy({
      'action': 'session',
      'origin': loginOrigin(source).origin,
      'target': target.origin,
      'active': source[#session] == true,
      'enabled': [1, true].contains(source['enabledCookieJar']),
      'revision': source['lastUpdateTime'],
    })['allowed'];
  } on FormatException {
    return false;
  }
}

_Jar _readCookies(Object? saved, int deadline, int now) {
  final cookies = _Jar();
  if (saved is String) {
    // The original four-field record stored the confirmed login as a single header.
    for (final part in cookieHeader(saved).split('; ')) {
      final i = part.indexOf('=');
      cookies[(name: part.substring(0, i), path: '/')] = (value: part.substring(i + 1), expiry: deadline);
    }
  } else if (saved is List) {
    for (final item in saved) {
      if (item case [String name, String path, String value, int expiry]) {
        if (expiry > now && expiry <= deadline && path.startsWith('/')) {
          cookies[(name: name, path: path)] = (value: value, expiry: expiry);
        }
      }
    }
  }
  return cookies;
}

bool _matches(String path, String scope) =>
    path == scope || path.startsWith(scope.endsWith('/') ? scope : '$scope/');

class SourceSession {
  SourceSession._(this._id, this._target, this._login, this._cookies, this.header);
  final String _id;
  final Uri _target;
  final _Login _login;
  final _Jar _cookies;
  final String header;

  // Apply only replies to requests that actually sent an approved session.
  // A logout, new login, or a concurrent rotation must not restore an older value.
  Future<void> receive(List<String> headers) => _withSession(_id, () async {
    final current = await _loadSession(_id, _target, _login.revision);
    if (current == null || current._login != _login) return;
    final cookies = {...current._cookies};
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now >= _login.deadline) return;
    final slash = _target.path.lastIndexOf('/');
    final defaultPath = slash <= 0 ? '/' : _target.path.substring(0, slash);
    var changed = false;
    for (final raw in headers.take(64)) {
      if (raw.length > 8192) continue;
      late Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(raw);
      } catch (_) {
        // Cookie parser errors may contain the raw header.
        continue;
      }
      final domain = cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      if (domain != null && domain != _target.host) continue;
      if (cookie.name.startsWith('__Host-') && (!cookie.secure || domain != null || cookie.path != '/')) continue;
      if (cookie.name.startsWith('__Secure-') && !cookie.secure) continue;
      final path = cookie.path?.startsWith('/') == true ? cookie.path! : defaultPath;
      if (path.length > 2048) continue;
      final key = (name: cookie.name, path: path);
      if (current._cookies[key] != _cookies[key]) continue;
      final age = cookie.maxAge;
      final expiry = age == null
          ? cookie.expires?.millisecondsSinceEpoch
          : now + age.clamp(0, _maximumAge.inSeconds) * 1000;
      if (expiry != null && expiry <= now) {
        changed = cookies.remove(key) != null || changed;
      } else {
        final next = (value: cookie.value, expiry: expiry?.clamp(now, _login.deadline));
        if (cookies[key] == next) continue;
        cookies[key] = next;
        changed = true;
      }
    }
    if (!changed) return;
    final size = cookies.entries.fold<int>(0, (n, e) => n + e.key.name.length + e.value.value.length + 3);
    if (size > 8194 || cookies.length > 128) return;
    final persistent = [
      for (final e in cookies.entries)
        if (e.value.expiry != null) [e.key.name, e.key.path, e.value.value, e.value.expiry],
    ];
    final temporary = {...cookies}..removeWhere((_, value) => value.expiry != null);
    if (cookies.isEmpty) {
      await _storage.delete(key: _id);
      _logins.remove(_id);
    } else {
      final data = jsonEncode([_target.origin, _login.revision, _login.deadline, persistent]);
      if (data.length > 32768) return;
      await _storage.write(key: _id, value: data);
    }
    _login.temporary = temporary;
  });
}

Future<SourceSession?> _loadSession(String id, Uri target, int revision) async {
  final raw = await _storage.read(key: id);
  if (raw == null) {
    _logins.remove(id);
    return null;
  }
  try {
    if (jsonDecode(raw) case [String origin, int savedRevision, int deadline, final saved]) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (deadline <= now) {
        _logins.remove(id);
        return null;
      }
      if (origin != target.origin || savedRevision != revision) return null;
      var login = _logins[id];
      if (login == null || login.revision != revision || login.deadline != deadline) {
        _logins.removeWhere((_, old) => old.deadline <= now);
        _logins[id] = login = _Login(revision, deadline);
      }
      final cookies = _readCookies(saved, deadline, now)..addAll(login.temporary);
      final requestPath = target.path.isEmpty ? '/' : target.path;
      final paths = cookies.keys.map((key) => key.path).where((p) => _matches(requestPath, p)).toSet().toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      if (paths.isEmpty) return null;
      final header = cookieHeader([
        for (final path in paths)
          for (final e in cookies.entries)
            if (e.key.path == path) '${e.key.name}=${e.value.value}',
      ].join('; '));
      return SourceSession._(id, target, login, cookies, header);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Future<SourceSession?> sourceSession(Map source, Uri target) async {
  if (!canUseSession(source, target)) return null;
  final id = _id(source);
  return _withSession(id, () => _loadSession(id, target, source['lastUpdateTime']));
}

Future<String?> sourceCookie(Map source, Uri target) async => (await sourceSession(source, target))?.header;
