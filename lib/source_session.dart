import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _storage = FlutterSecureStorage();

Uri loginOrigin(Map source) {
  final url = Uri.parse(source['bookSourceUrl'] ?? source['sourceUrl']);
  if (url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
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
  if (target.scheme != 'https' ||
      target.userInfo.isNotEmpty ||
      source[#session] != true ||
      source['lastUpdateTime'] is! int ||
      ![1, true].contains(source['enabledCookieJar'])) {
    return false;
  }
  try {
    return loginOrigin(source).origin == target.origin;
  } on FormatException {
    return false;
  }
}

Future<String?> sourceCookie(Map source, Uri target) async {
  if (!canUseSession(source, target)) return null;
  final raw = await _storage.read(key: _id(source));
  if (raw == null) return null;
  final List value = jsonDecode(raw);
  if (value[0] != target.origin ||
      value[1] != source['lastUpdateTime'] ||
      value[2] <= DateTime.now().millisecondsSinceEpoch) {
    return null;
  }
  return cookieHeader(value[3]);
}
