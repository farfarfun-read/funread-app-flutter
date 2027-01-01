import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:path_provider/path_provider.dart';

import 'source_reader.dart';
import 'source_session.dart';

typedef _Clip = ({File file, int length, String type, DateTime expires});
typedef _PendingClip = ({File file, RandomAccessFile sink});
typedef _ByteRange = ({int? first, int? last});

final _range = RegExp(r'^bytes=(\d*)-(\d*)$', caseSensitive: false);

// A seek requests one segment. Reject malformed ranges before they can
// trigger a full download, even when this is the first request for a track.
_ByteRange? _parseRange(String value) {
  final match = _range.firstMatch(value);
  if (match == null) return null;
  final first = int.tryParse(match[1]!);
  final last = int.tryParse(match[2]!);
  if (first == null && match[1]!.isNotEmpty || last == null && match[2]!.isNotEmpty) return null;
  if (first == null ? last == null || last == 0 : last != null && last < first) return null;
  return (first: first, last: last);
}

String _nonce() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Future<bool> _directory(Directory directory) async =>
    await FileSystemEntity.type(directory.path, followLinks: false) == FileSystemEntityType.directory;

Future<void> _remove(File file) async {
  try {
    if (await _directory(file.parent) &&
        await FileSystemEntity.type(file.path, followLinks: false) == FileSystemEntityType.file) {
      await file.delete();
    }
  } on FileSystemException {
    // The OS can reclaim temporary files at any time.
  }
}

final videoStreams = PlaybackCache(video: true, capacity: 512 << 20);

// Audio is session-only. A completed public video survives restarts until
// expiry or eviction. Never store playable URLs, headers or page titles.
class PlaybackCache {
  PlaybackCache({this.cache = getTemporaryDirectory, this.capacity = 100 << 20, this.video = false});
  final bool video;
  final cached = ValueNotifier(false);
  final Future<Directory> Function() cache;
  final int capacity;
  late final _directoryPath = _prepare();
  final _files = <String, _Clip>{};
  _Track? _track;
  int _generation = 0;
  int _revision = 0;

  Future<Directory?> _prepare() async {
    try {
      final dir = Directory('${(await cache()).path}/funread-${video ? 'video' : 'audio'}');
      await dir.create();
      if (!await _directory(dir)) return null;
      final owned = RegExp(r'^track-[a-f0-9]{32}\.bin$');
      // Remove leftovers from a killed process without following links.
      await for (final entry in dir.list(followLinks: false)) {
        if (entry is File && owned.hasMatch(entry.uri.pathSegments.last)) await _remove(entry);
      }
      if (video) {
        final names = RegExp(r'^([a-f0-9]{64})-(\d{13})-(\d{1,10})-(mp4|webm|ogg|octet)\.bin$');
        await for (final file in dir.list(followLinks: false)) {
          if (file is! File) continue;
          final match = names.firstMatch(file.uri.pathSegments.last);
          if (match == null) continue;
          final expires = DateTime.fromMillisecondsSinceEpoch(int.parse(match[2]!));
          final length = int.parse(match[3]!);
          if (expires.isBefore(DateTime.now()) || length > capacity || await file.length() != length) {
            await _remove(file);
            continue;
          }
          final type = match[4] == 'octet' ? 'application/octet-stream' : 'video/${match[4]}';
          _files[match[1]!] = (file: file, length: length, expires: expires, type: type);
        }
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<({Uri uri, Map<String, String>? headers})> open(Uri url, Map source) async {
    final generation = ++_generation;
    cached.value = false;
    final previous = _track;
    _track = null;
    await previous?.close();
    if (!video && url.scheme == 'file') return (uri: url, headers: null);
    sourceUri(url.toString());
    final headers = video ? {'User-Agent': sourceWebUserAgent(source)} : audioStreamHeaders(source);
    final direct = (uri: url, headers: headers);
    // Keep adaptive manifests and their relative segment URLs in Media3.
    if ([url.path, url.fragment].any((part) => RegExp(r'\.(m3u8|mpd)$', caseSensitive: false).hasMatch(part))) {
      return direct;
    }
    if (generation != _generation) throw const FormatException('播放内容已切换');
    if (video) await _directoryPath;
    if (generation != _generation) throw const FormatException('播放内容已切换');
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } on SocketException {
      return direct;
    }
    if (generation != _generation) {
      await server.close(force: true);
      throw const FormatException('播放内容已切换');
    }
    final track = _track = _Track(this, server, url, source, headers);
    return (uri: track.start(), headers: null);
  }

  Future<void> stop(Uri uri) async {
    final track = _track;
    if (track == null || uri != track.address) return;
    _track = null;
    await track.close();
  }

  Future<void> removeCurrent() async {
    final track = _track;
    if (track == null) return;
    _revision++;
    cached.value = false;
    final clip = _files.remove(track._key);
    if (clip != null) await _remove(clip.file);
  }

  Future<void> invalidate() async {
    cached.value = false;
    _revision++;
    final opening = _track?._partial;
    final expired = [for (final clip in _files.values) clip.file];
    _files.clear();
    // Opening in write mode can recreate a just-deleted file. Wait for
    // that operation only, never for a slow or stalled playback stream.
    if (await opening case final partial?) expired.add(partial.file);
    for (final file in expired) {
      await _remove(file);
    }
  }

  /// Explicit cache cleanup also sweeps files left by a killed process.
  /// The active track's playback connection is independent of the writes.
  Future<void> purge() async {
    if (video) await _directoryPath;
    await invalidate();
    if (!video) await _directoryPath;
  }

  Future<void> clear() async {
    _generation++;
    final previous = _track;
    _track = null;
    await Future.wait([invalidate(), if (previous != null) previous.close()]);
  }

  Future<_PendingClip?> _reserve(int size, int revision, Future<void> closed) async {
    // Closing a chapter cannot depend on the platform directory provider.
    final dir = await Future.any<Directory?>([_directoryPath, closed.then((_) => null)]);
    File? file;
    try {
      if (dir == null || revision != _revision || !await _directory(dir)) return null;
      var used = _files.values.fold<int>(0, (sum, clip) => sum + clip.length);
      while (_files.isNotEmpty && (used + size > capacity || _files.length >= 128)) {
        if (revision != _revision) return null;
        final oldest = _files.remove(_files.keys.first)!;
        used -= oldest.length;
        await _remove(oldest.file);
      }
      if (revision != _revision) return null;
      file = await File('${dir.path}/track-${_nonce()}.bin').create(exclusive: true);
      return (file: file, sink: await file.open(mode: FileMode.writeOnly));
    } on FileSystemException {
      if (file != null) await _remove(file);
      return null;
    }
  }
}

class _Track {
  _Track(this.cache, this.server, this.url, this.source, this.headers);
  final PlaybackCache cache;
  final HttpServer server;
  final Uri url;
  final Map source;
  final Map<String, String> headers;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..autoUncompress = false
    ..findProxy = (_) => 'DIRECT';
  final _path = '/${_nonce()}';
  final _pending = <Future<void>>{};
  final _closed = Completer<void>();
  late final _key = sha256.convert(utf8.encode(jsonEncode([
    cache.video ? source['sourceUrl'] : source['bookSourceUrl'], source['lastUpdateTime'], url.toString(), headers,
  ]))).toString();
  bool _writing = false;
  Future<_PendingClip?>? _partial;
  bool get _live => cache._track == this;

  late final address = Uri.http('127.0.0.1:${server.port}', _path);

  Uri start() {
    server.idleTimeout = const Duration(seconds: 12);
    server.listen((request) {
      final done = _serve(request);
      _pending.add(done);
      done.whenComplete(() => _pending.remove(done));
    }, onError: (Object _) {});
    return address;
  }

  Future<void> close() async {
    _closed.complete();
    _client.close(force: true);
    await server.close(force: true);
    await Future.wait(_pending.toList());
  }

  Future<HttpClientResponse> _fetch(String method, String? range, SourceSession? session) async {
    final authenticated = session != null;
    var target = url;
    for (var hop = 0; hop < 6 && _live; hop++) {
      final upstream = await _client.openUrl(method, target);
      upstream.followRedirects = false;
      headers.forEach(upstream.headers.set);
      upstream.headers.set('accept-encoding', 'identity');
      if (range != null) upstream.headers.set('range', range);
      if (session != null) upstream.headers.set('cookie', session.header);
      final response = await upstream.close().timeout(const Duration(seconds: 35));
      final cookies = response.headers['set-cookie'];
      if (session != null && cookies != null) await session.receive(cookies);
      if (!response.isRedirect) return response;
      await response.listen(null).cancel();
      target = sourceUri(response.headers.value('location') ?? '', target);
      // Check cookie path and current login on each same-origin hop. Never
      // give a redirected host the original credentials or expose them locally.
      if (authenticated) {
        if (target.origin != url.origin) throw const FormatException('登录请求不可跨站跳转');
        session = await sourceSession(source, target);
      }
    }
    throw const FormatException('音频重定向次数过多或播放已取消');
  }

  Future<void> _serve(HttpRequest request) async {
    final out = request.response;
    // Send even a small first packet immediately. Native seeks and stopping
    // can close the player socket while the origin is still sending bytes.
    out.bufferOutput = false;
    out.headers.set('cache-control', 'no-store');
    out.done.ignore();
    try {
      if (!_live || request.uri.path != _path || request.uri.hasQuery ||
          request.headers.host != '127.0.0.1' || request.headers['origin'] != null) {
        out.statusCode = 404;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        out.statusCode = 405;
        return;
      }
      final range = request.headers['range']?.join(',');
      final selection = range == null ? null : _parseRange(range);
      final session = cache.video ? null : await sourceSession(source, url);
      final clip = session == null ? cache._files[_key] : null;
      if (range != null && selection == null) {
        out.statusCode = 416;
        if (clip != null) out.headers.set('content-range', 'bytes */${clip.length}');
        return;
      }
      if (clip != null && await _cached(request, clip, selection)) return;
      if (!_live) return;
      final revision = cache._revision;
      final incoming = await _fetch(request.method, range, session);
      out.statusCode = incoming.statusCode;
      for (final header in ['content-type', 'content-range', 'accept-ranges', 'content-encoding']) {
        final value = incoming.headers.value(header);
        if (value != null) out.headers.set(header, value);
      }
      final length = incoming.contentLength;
      out.contentLength = length;
      final body = incoming.timeout(const Duration(seconds: 35));
      final type = incoming.headers.contentType?.mimeType ?? 'application/octet-stream';
      final control = incoming.headers['cache-control']?.join(',').toLowerCase() ?? '';
      final lifetime = int.tryParse(RegExp(r'\bmax-age\s*=\s*(\d+)').firstMatch(control)?[1] ?? '') ?? 86400;
      final complete = incoming.statusCode == 200 ||
          incoming.statusCode == 206 && incoming.headers.value('content-range') == 'bytes 0-${length - 1}/$length';
      if (request.method == 'GET' && complete && revision == cache._revision &&
          length > 0 && length <= cache.capacity && !_writing && _live &&
          session == null && incoming.headers['set-cookie'] == null &&
          (incoming.headers.value('content-encoding') ?? 'identity').toLowerCase() == 'identity' &&
          (type == 'application/octet-stream' || type == 'video/mp4' ||
              (cache.video ? type == 'video/webm' || type == 'video/ogg' : type.startsWith('audio/'))) &&
          lifetime > 0 && !RegExp(r'no-store|no-cache|private').hasMatch(control)) {
        final expires = DateTime.now().add(Duration(seconds: min(lifetime, 86400)));
        _writing = true;
        try {
          await _copy(out, body, length, type, expires, revision);
        } finally {
          _writing = false;
        }
      } else {
        await for (final chunk in body) {
          out.add(chunk);
          await out.flush();
        }
      }
    } catch (_) {
      // A seek closes the previous connection. Errors can contain signed URLs.
      try {
        out.statusCode = 502;
      } catch (_) {}
    } finally {
      try {
        await out.close();
      } catch (_) {}
    }
  }

  Future<bool> _cached(HttpRequest request, _Clip clip, _ByteRange? range) async {
    final length = clip.length;
    if (DateTime.now().isAfter(clip.expires) || !await _directory(clip.file.parent) ||
        await FileSystemEntity.type(clip.file.path, followLinks: false) != FileSystemEntityType.file ||
        await clip.file.length() != length) {
      if (cache._files[_key] == clip) cache._files.remove(_key);
      await _remove(clip.file);
      return false;
    }
    if (!_live || cache._files[_key] != clip) return false;
    cache._files..remove(_key)..[_key] = clip;
    cache.cached.value = true;
    final out = request.response;
    out.headers.set('accept-ranges', 'bytes');
    out.headers.set('content-type', clip.type);
    var start = 0, end = length;
    if (range != null) {
      final (:first, :last) = range;
      if (first != null && first >= length) {
        out.statusCode = 416;
        out.headers.set('content-range', 'bytes */$length');
        return true;
      }
      start = first ?? max(0, length - last!);
      if (first != null && last != null) end = min(length - 1, last) + 1;
      out.statusCode = 206;
      out.headers.set('content-range', 'bytes $start-${end - 1}/$length');
    }
    out.contentLength = end - start;
    if (request.method == 'GET') await out.addStream(clip.file.openRead(start, end));
    return true;
  }

  Future<void> _copy(HttpResponse out, Stream<List<int>> body, int length, String type, DateTime expires, int revision) async {
    File? file;
    RandomAccessFile? sink;
    var count = 0;
    List<int>? last;
    try {
      await for (final chunk in body) {
        if (!_live) return;
        count += chunk.length;
        // Give the player its first packet before even looking up the cache
        // directory. Publish a complete clip before exposing EOF to the player.
        if (count == length) {
          if (length == chunk.length && length > 1) {
            // A short response can arrive in a single packet.
            out.add(chunk.sublist(0, length - 1));
            await out.flush();
            last = [chunk.last];
          } else {
            last = chunk;
          }
        } else {
          out.add(chunk);
          await out.flush();
        }
        if (!_live) return;
        if (_partial == null && revision == cache._revision) {
          _partial = cache._reserve(length, revision, _closed.future);
          final pending = await _partial;
          file = pending?.file;
          sink = pending?.sink;
        }
        if (sink != null && revision != cache._revision) {
          await sink.close();
          sink = null;
        }
        if (sink != null && count <= length) {
          try {
            await sink.writeFrom(chunk);
          } on FileSystemException {
            await sink.close();
            sink = null;
          }
        }
      }
      if (file != null && sink != null && count == length) {
        await sink.close();
        sink = null;
        if (_live && revision == cache._revision) {
          if (cache.video) {
            final ext = type == 'application/octet-stream' ? 'octet' : type.split('/').last;
            file = await file.rename('${file.parent.path}/$_key-${expires.millisecondsSinceEpoch}-$length-$ext.bin');
            if (!_live || revision != cache._revision) return;
          }
          final old = cache._files[_key];
          cache._files[_key] = (file: file, length: length, type: type, expires: expires);
          file = null;
          cache.cached.value = true;
          if (old != null && old.file.path != cache._files[_key]?.file.path) await _remove(old.file);
        }
      }
    } on FileSystemException {
      // The OS can reclaim the temporary file between close and rename.
      if (last == null) rethrow;
    } finally {
      try {
        await sink?.close();
        if (last != null && _live) out.add(last);
      } finally {
        if (file != null) await _remove(file);
        _partial = null;
      }
    }
  }
}
