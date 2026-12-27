import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

const _storage = FlutterSecureStorage();

Uri loginOrigin(Map source) {
  final value = source['bookSourceUrl'] ?? source['sourceUrl'];
  final url = value is String ? Uri.tryParse(value) : null;
  if (url == null || url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
    throw const FormatException('登录需要 HTTPS 来源地址');
  }
  return Uri.parse(url.origin);
}

String _id(Map source) =>
    'login.${base64Url.encode(utf8.encode(jsonEncode([source['bookSourceUrl'], source['sourceUrl']])))}';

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

Future<void> saveSession(Map source, String? raw) async {
  if (raw == null) {
    await _storage.delete(key: _id(source));
    return;
  }
  final origin = loginOrigin(source);
  final revision = source['lastUpdateTime'] as int;
  final expires = DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
  await _storage.write(key: _id(source), value: jsonEncode([origin.origin, revision, expires, cookieHeader(raw)]));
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

Future<String?> sourceCookie(Map source, Uri target) async {
  if (!canUseSession(source, target)) return null;
  final raw = await _storage.read(key: _id(source));
  if (raw == null) return null;
  try {
    if (jsonDecode(raw) case [String origin, int revision, int expiry, String header]) {
      if (origin == target.origin &&
          revision == source['lastUpdateTime'] &&
          expiry > DateTime.now().millisecondsSinceEpoch) {
        return cookieHeader(header);
      }
    }
  } on FormatException {
    return null;
  }
  return null;
}
