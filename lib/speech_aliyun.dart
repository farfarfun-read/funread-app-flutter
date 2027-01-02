part of 'source_session.dart';

// The bundled rule uses JavaImporter, which the rule sandbox cannot and
// should not provide. Keep the RPC signature and the returned token entirely
// outside JavaScript. Neither endpoint is read from an imported rule.
final class AliyunSpeech {
  AliyunSpeech._(this._application, this._token);
  final String _application, _token;

  static const _meta = 'nls-meta.cn-shanghai.aliyuncs.com';
  static const _gateway = 'https://nls-gateway.cn-shanghai.aliyuncs.com/stream/v1/tts';
  static final _original = rootBundle.loadString('android/app/src/main/assets/defaultData/httpTTS.json')
      .then((text) => (jsonDecode(text) as List).whereType<Map>().singleWhere((row) => row['id'] == -29));

  static Future<bool> matches(Map engine) async {
    if (engine['id'] != -29 || engine['lastUpdateTime'] is! int) return false;
    final original = await _original;
    for (final key in ['name', 'url', 'loginUrl', 'loginCheckJs', 'contentType']) {
      if (engine[key] != original[key]) return false;
    }
    if (['jsLib', 'header'].any((key) => (engine[key] ?? '').toString().trim().isNotEmpty)) return false;
    try {
      final fields = engine['loginUi'];
      if (jsonEncode(fields is String ? jsonDecode(fields) : fields) != jsonEncode(original['loginUi'])) return false;
    } on FormatException {
      return false;
    }
    return true;
  }

  static String _escape(String value) => Uri.encodeQueryComponent(value).replaceAll('+', '%20')
      .replaceAll('*', '%2A').replaceAll('%7E', '~');

  static Uri _createToken(String id, String secret) {
    final timestamp = DateTime.now().toUtc().toIso8601String().split('.').first;
    final random = Random.secure();
    final nonce = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    final parameters = {
      'AccessKeyId': id,
      'Action': 'CreateToken',
      'Format': 'JSON',
      'RegionId': 'cn-shanghai',
      'SignatureMethod': 'HMAC-SHA1',
      'SignatureNonce': nonce,
      'SignatureVersion': '1.0',
      'Timestamp': '${timestamp}Z',
      'Version': '2019-02-28',
    };
    final query = parameters.entries.map((e) => '${e.key}=${_escape(e.value)}').join('&');
    final mac = Hmac(sha1, utf8.encode('$secret&'));
    final signature = base64.encode(mac.convert(utf8.encode('GET&%2F&${_escape(query)}')).bytes);
    return Uri.parse('https://$_meta/?Signature=${_escape(signature)}&$query');
  }

  static bool _field(String text) => RegExp(r'^[A-Za-z0-9._-]{1,256}$').hasMatch(text);

  /// Only the temporary token and the project key are retained. Never send
  /// the long-lived secret, speech text or project key to the token endpoint.
  static Future<void> login(Map engine, List values, {
    required bool Function() current, http.Client? client,
  }) async {
    if (!await matches(engine)) throw const FormatException('仅内置阿里云语音支持此登录方式');
    if (values case [String application, String access, String secret]
        when _field(application) && _field(access) && _field(secret)) {
      final transport = client ?? http.Client();
      try {
        final request = http.Request('GET', _createToken(access, secret))..followRedirects = false;
        final response = await transport.send(request).timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) throw const FormatException();
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream.timeout(const Duration(seconds: 10))) {
          if (bytes.length + chunk.length > 65536) throw const FormatException();
          bytes.add(chunk);
        }
        final result = jsonDecode(utf8.decode(bytes.takeBytes()));
        if (result case {'Token': {'Id': String token, 'ExpireTime': int expiry}} when _field(token)) {
          final now = DateTime.now().millisecondsSinceEpoch;
          final deadline = expiry * 1000;
          if (deadline <= now || deadline - now > const Duration(days: 7).inMilliseconds) {
            throw const FormatException();
          }
          if (!current()) return;
          final source = speechLoginSource(engine)!;
          final key = _id(source);
          final record = [loginOrigin(source).origin, engine['lastUpdateTime'], deadline,
            {'AppKey': application, 'X-NLS-Token': token}];
          await _withSession(key, () async {
            if (!current()) return;
            await _storage.write(key: key, value: jsonEncode(record));
            _logins.remove(key);
          });
          return;
        }
        throw const FormatException();
      } catch (_) {
        // Server messages and transport exceptions can contain the signed URL.
        throw const FormatException('阿里云语音登录失败，请检查密钥、权限和网络');
      } finally {
        if (client == null) transport.close();
      }
    }
    throw const FormatException('请填写正确的 AppKey、AccessKeyId 和 AccessKeySecret');
  }

  static Future<AliyunSpeech?> read(Map engine) => _load(engine);

  static Future<AliyunSpeech?> _load(Map engine, {String? invalidate}) async {
    if (!await matches(engine)) return null;
    final key = _id(speechLoginSource(engine)!);
    return _withSession(key, () async {
      final raw = await _storage.read(key: key);
      if (raw == null) return null;
      try {
        if (jsonDecode(raw) case [String origin, int revision, int deadline,
              {'AppKey': String application, 'X-NLS-Token': String token}]
            when revision == engine['lastUpdateTime'] && origin == Uri.parse(_gateway).origin &&
                _field(application) && _field(token)) {
          if (token != invalidate && deadline > DateTime.now().millisecondsSinceEpoch) {
            return AliyunSpeech._(application, token);
          }
          await _storage.delete(key: key);
        }
      } on FormatException {
        return null;
      }
      return null;
    });
  }

  String get loginHeader => jsonEncode({'X-NLS-Token': _token});

  String request(String text, int rate) {
    final options = {
      'method': 'POST',
      'headers': {'Content-Type': 'application/json'},
      'body': {'appkey': _application, 'text': text, 'format': 'mp3', 'volume': 100, 'speech_rate': rate * 20 - 400},
    };
    return '$_gateway,${jsonEncode(options)}';
  }

  Future<void> authorize(HttpClientRequest request, Map engine) async {
    if (request.method != 'POST' || request.uri.toString() != _gateway) {
      throw const FormatException('阿里云语音登录仅限官方合成地址');
    }
    // A concurrent rate-limit wait may outlive a logout or a second login.
    final current = await read(engine);
    if (current == null || current._token != _token || current._application != _application) {
      throw const FormatException('登录状态已过期或变更');
    }
    request.headers.set('X-NLS-Token', _token);
  }

  /// The bundled login check recognizes status 40000001. Discard that token
  /// only, and let the user sign in again instead of replaying the text.
  Future<void> checkError(Map engine, int status, Stream<List<int>> body) async {
    if (status != HttpStatus.unauthorized) {
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in body) {
        if (bytes.length + chunk.length > 65536) return;
        bytes.add(chunk);
      }
      try {
        final data = jsonDecode(utf8.decode(bytes.takeBytes()));
        if (data is! Map || data['status']?.toString() != '40000001') return;
      } on FormatException {
        return;
      }
    }
    await _load(engine, invalidate: _token);
  }
}
