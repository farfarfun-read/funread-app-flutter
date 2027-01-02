import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'source_reader.dart';

const _storage = FlutterSecureStorage();
const _key = 'funread.directLinkUploadRule';
const _asset = 'android/app/src/main/assets/defaultData/directLinkUpload.json';

class DirectLinkRule {
  DirectLinkRule._(this.url, this.rule, this.summary, this.compress);
  final String url, rule, summary;
  final bool compress;

  factory DirectLinkRule.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('直链上传规则格式无效');
    String requiredField(String key, String label) {
      final text = value[key];
      if (text is! String || text.trim().isEmpty) throw FormatException('$label不能为空');
      if (text.length > 32768) throw FormatException('$label过长');
      return text.trim();
    }

    if (value['compress'] != null && value['compress'] is! bool) {
      throw const FormatException('压缩选项格式无效');
    }
    return DirectLinkRule._(
      requiredField('uploadUrl', '上传 URL'),
      requiredField('downloadUrlRule', '下载 URL 规则'),
      requiredField('summary', '注释'),
      value['compress'] == true,
    );
  }

  factory DirectLinkRule.fromFields(Map fields) => DirectLinkRule.fromJson({
    'uploadUrl': fields['url'], 'downloadUrlRule': fields['rule'],
    'summary': fields['summary'], 'compress': fields['compress'],
  });

  Map<String, Object> get fields => {'url': url, 'rule': rule, 'summary': summary, 'compress': compress};
  Map<String, Object> toJson() => {
    'uploadUrl': url, 'downloadUrlRule': rule, 'summary': summary, 'compress': compress,
  };

  Future<void> save() => _storage.write(key: _key, value: jsonEncode(this));

  static Future<List<DirectLinkRule>> defaults() async =>
      (jsonDecode(await rootBundle.loadString(_asset)) as List).map(DirectLinkRule.fromJson).toList();

  static Future<DirectLinkRule?> legacy(Directory support) async {
    const key = 'directLinkUploadRule.json';
    final hash = key.codeUnits.fold(0, (value, unit) => (value * 31 + unit).toSigned(32));
    final file = File('${support.path}/ACache/$hash');
    if (!await file.exists() || await file.resolveSymbolicLinks() != file.path || await file.length() > 256 << 10) {
      return null;
    }
    try {
      return DirectLinkRule.fromJson(jsonDecode(await file.readAsString()));
    } on FormatException {
      return null;
    }
  }

  static Future<DirectLinkRule?> configured() async {
    final value = await _storage.read(key: _key);
    if (value != null) return DirectLinkRule.fromJson(jsonDecode(value));
    if (Platform.isAndroid) {
      final migrated = await legacy(await getApplicationSupportDirectory());
      if (migrated != null) {
        await migrated.save();
        return migrated;
      }
    }
    return null;
  }

  static Future<DirectLinkRule> load() async => await configured() ?? (await defaults()).first;

  // Resolve dynamic URLs only for an explicit upload. Never execute a network
  // action from a pasted rule, and keep the confirmed origin fixed.
  Future<({Uri target, String part, Map<String, String> fields})> request() async {
    const invalid = FormatException('请使用包含 fileRequest 的 POST multipart/form-data 上传规则');
    try {
      final template = url;
      final address = template.contains(RegExp(r'\{\{|<|@js:', caseSensitive: false))
          ? await Isolate.run(() => sourceUrlRule(template, const {}, '', 1))
          : template;
      final split = address.indexOf(RegExp(r',\s*\{'));
      if (split < 1 || address.length > 65536) throw invalid;
      final raw = address.substring(0, split);
      final target = sourceUri(raw);
      if (target.hasFragment || raw.contains(RegExp(r'[\x00-\x20\\]'))) throw invalid;
      final options = jsonDecode(address.substring(split + 1));
      if (options is! Map || (options['method'] ?? 'POST').toString().toUpperCase() != 'POST' ||
          (options['type'] ?? 'multipart/form-data').toString().toLowerCase() != 'multipart/form-data') {
        throw invalid;
      }
      final body = options['body'] is String ? jsonDecode(options['body']) : options['body'];
      if (body is! Map || body.length > 64) throw invalid;
      String? part;
      final fields = <String, String>{};
      for (final entry in body.entries) {
        final String key = entry.key;
        if (key.isEmpty || key.length > 128 || key.contains(RegExp(r'[\x00-\x1f"\\]'))) throw invalid;
        final value = entry.value;
        if (value == 'fileRequest') {
          if (part != null) throw invalid;
          part = key;
        } else if (value is String || value is num || value is bool) {
          fields[key] = value.toString();
        } else {
          throw invalid;
        }
      }
      if (part == null) throw invalid;
      return (target: target, part: part, fields: fields);
    } catch (_) {
      throw invalid;
    }
  }

  Future<String?> upload(String name, Uint8List json, {
    required Future<bool> Function(Uri target) confirm,
  }) async {
    if (name.length > 255 || !RegExp(r'^[\w.-]+\.json$').hasMatch(name) || json.isEmpty || json.length > 8 << 20) {
      throw const FormatException('仅支持上传不超过 8 MB 的 JSON 文件');
    }
    final (:target, :part, :fields) = await request();
    if (!await confirm(target)) return null;
    final payload = compress ? await sharedJsonArchive(json, name: name) : json;
    final form = http.MultipartRequest('POST', target)
      ..followRedirects = false
      ..fields.addAll(fields)
      ..files.add(http.MultipartFile.fromBytes(part, payload,
        filename: compress ? '$name.zip' : name,
        contentType: http.MediaType('application', compress ? 'zip' : 'json'),
      ));
    final connection = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    connection.findProxy = (_) => 'DIRECT';
    final client = IOClient(connection);
    Future<String> exchange() async {
      final response = await client.send(form);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException('上传失败，HTTP ${response.statusCode}');
      }
      final data = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (data.length + chunk.length > 1 << 20) throw const FormatException('上传结果过大');
        data.add(chunk);
      }
      return uploadedLink(target, utf8.decode(data.takeBytes(), allowMalformed: true), rule);
    }

    try {
      return await exchange().timeout(const Duration(seconds: 35));
    } on FormatException {
      rethrow;
    } on TimeoutException {
      throw const FormatException('上传超时');
    } catch (_) {
      // HttpClient errors may include query parameters from the private URL.
      throw const FormatException('无法连接上传服务，请检查网络和上传规则');
    } finally {
      client.close();
    }
  }
}
