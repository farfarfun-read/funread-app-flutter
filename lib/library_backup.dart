import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'reading_settings.dart';
import 'api.dart';

Map<String, dynamic> portableSettings(Map values) => {
  for (final key in [
    'night',
    'unread',
    'time',
    'record',
    'defaultToRead',
    'dayTitle',
    'nightTitle',
    'dayLogo',
    'nightLogo',
  ])
    if (values[key] is bool) key: values[key],
  for (final entry in const {'sort': 5, 'layout': 3, 'recordSort': 2, 'mangaFlags': 511}.entries)
    if (values[entry.key] case final int value when value >= 0 && value <= entry.value) entry.key: value,
  if (values['readingStyle'] case final Map style) 'readingStyle': readingSettings(style),
  if (values['fontSize'] case final num value when value >= 12 && value <= 48) 'fontSize': value.toDouble(),
};

class Dav {
  Dav(String url, String username, String password)
    : root = Uri.parse(url.endsWith('/') ? url : '$url/'),
      _authorization = 'Basic ${base64Encode(utf8.encode('$username:$password'))}' {
    if (root.scheme != 'https' ||
        root.host.isEmpty ||
        root.userInfo.isNotEmpty ||
        root.hasQuery ||
        root.hasFragment) {
      throw const FormatException('请输入不含账号和查询参数的 HTTPS 目录地址');
    }
    if (username.isEmpty || username.contains(':') || password.isEmpty) throw const FormatException('请填写账号和密码');
  }
  final Uri root;
  final String _authorization;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  void close() => _client.close(force: true);

  Future<(String?, String?)> _send(
    String method,
    String path, {
    String? text,
    File? upload,
    File? download,
    String? revision,
    bool create = false,
  }) async {
    final url = root.resolve(path);
    if (url.origin != root.origin || !url.path.startsWith(root.path)) throw const FormatException('远程目录无效');
    final request = await _client.openUrl(method, url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, _authorization);
    if (revision != null) request.headers.set(HttpHeaders.ifMatchHeader, revision);
    if (create) request.headers.set(HttpHeaders.ifNoneMatchHeader, '*');
    if (method == 'PROPFIND') {
      request.headers.set('Depth', '1');
      request.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
      request.write(
        '<propfind xmlns="DAV:"><prop><displayname/><resourcetype/><getcontentlength/><getlastmodified/></prop></propfind>',
      );
    } else if (upload != null) {
      request.contentLength = await upload.length();
      request.headers.contentType = ContentType('application', 'zip');
      await request.addStream(upload.openRead());
    } else if (text != null) {
      request.headers.contentType = ContentType.json;
      final bytes = utf8.encode(text);
      request.contentLength = bytes.length;
      request.add(bytes);
    } else {
      request.contentLength = 0;
    }
    final response = await request.close().timeout(const Duration(seconds: 45));
    final status = response.statusCode;
    if (method == 'GET' && status == 404 && download == null) {
      await response.drain<void>();
      return (null, null);
    }
    if (status == 412) throw const FormatException('远程数据已更新，请重新同步');
    if ((status < 200 || status >= 300) && !(method == 'MKCOL' && status == 405)) {
      throw HttpException('$method HTTP $status');
    }
    final tag = response.headers.value(HttpHeaders.etagHeader);
    final bytes = <int>[];
    var total = 0;
    final sink = download?.openWrite();
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 45))) {
        total += chunk.length;
        if (total > (download == null ? 8 << 20 : 8 << 30)) throw const FormatException('远程文件过大');
        if (sink != null) {
          sink.add(chunk);
          if (total % (4 << 20) < chunk.length) await sink.flush();
        } else if (method == 'GET' || method == 'PROPFIND') {
          bytes.addAll(chunk);
        }
      }
    } finally {
      await sink?.close();
    }
    return (utf8.decode(bytes), tag);
  }

  Future<List<String>> backups() async {
    final (xml, _) = await _send('PROPFIND', '');
    final files = [
      for (final row in davEntries(xml!))
        if (row['directory'] == false && RegExp(r'^FunRead-[0-9]+\.zip$').hasMatch(row['name']))
          row['name'] as String,
    ];
    files.sort((a, b) => b.compareTo(a));
    return files;
  }

  Future<void> upload(File file) async {
    await _send('PUT', 'FunRead-${DateTime.now().millisecondsSinceEpoch}.zip', upload: file, create: true);
  }

  Future<void> download(String name, File file) async {
    await _send('GET', Uri.encodeComponent(name), download: file);
  }

  Future<void> sync(Library db, void Function(int, int) progress) async {
    final books = await db.books();
    final names = <String>{};
    for (final book in books) {
      if (!names.add(progressFile(book))) throw const FormatException('多本书的进度文件名相同，请先修改书名或作者');
    }
    await _send('MKCOL', 'bookProgress/');
    for (final (index, book) in books.indexed) {
      final path = 'bookProgress/${progressFile(book)}';
      final (remote, tag) = await _send('GET', path);
      final plan = await db.syncProgress(book, remote);
      if (plan.first == 'upload') {
        if (remote != null && (tag == null || tag.startsWith('W/'))) {
          throw const FormatException('服务端未返回有效的 ETag，已保留远端进度');
        }
        final String body = plan[1];
        await _send('PUT', path, text: body, revision: tag, create: remote == null);
        await db.syncProgress(book, body);
      }
      progress(index + 1, books.length);
    }
  }
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.library,
    required this.directory,
    required this.settings,
    required this.onSettings,
  });
  final Library library;
  final Directory directory;
  final Map settings;
  final Future<void> Function(Map<String, dynamic>) onSettings;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'funread.webdav';
  final _address = TextEditingController(text: 'https://dav.jianguoyun.com/dav/');
  final _user = TextEditingController();
  final _password = TextEditingController();
  Dav? _dav;
  bool _busy = true;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (!mounted || raw == null) return;
      final settings = jsonDecode(raw);
      _address.text = settings[0];
      _user.text = settings[1];
      _password.text = settings[2];
    } catch (e) {
      _status = '读取账号失败  $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _dav?.close();
    _address.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<bool> _confirm(bool restore) async =>
      (await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(restore ? '合并备份？' : '创建备份？'),
          content: Text(
            restore
                ? '只导入未占用的记录，保留现有书籍，应用备份中的阅读与显示设置。备份可包含书源脚本，请仅恢复可信文件。'
                : '包含本地电子书、书源规则与请求头、订阅、收藏、书签、阅读记录和显示设置。备份文件未加密，请妥善保管。',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确定')),
          ],
        ),
      )) ==
      true;

  Future<String> _restore(Dav? dav) async {
    XFile? local;
    String? remote;
    if (dav == null) {
      local = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'FunRead', extensions: ['zip']),
        ],
      );
      if (local == null) return '';
    } else {
      final files = await dav.backups();
      if (!mounted) return '';
      if (files.isEmpty) return '没有远程备份';
      remote = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (context, i) =>
                ListTile(title: Text(files[i]), onTap: () => Navigator.pop(context, files[i])),
          ),
        ),
      );
      if (remote == null) return '';
    }
    if (!mounted || !await _confirm(true)) return '';
    final root = await Directory('${widget.directory.path}/backups').create(recursive: true);
    final stage = await root.createTemp('restore-');
    try {
      final file = File('${stage.path}/copy.zip');
      if (dav == null) {
        await local!.saveTo(file.path);
      } else {
        await dav.download(remote!, file);
      }
      if (!mounted) return '';
      final result = await widget.library.restore(file.path);
      if (mounted) await widget.onSettings(portableSettings(result['settings'] as Map));
      return '恢复完成，新增 ${result['books']} 本书';
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _run(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = action;
    });
    try {
      final remote = !action.startsWith('本地') && action != '忘记账号';
      final address = _address.text.trim(), user = _user.text.trim(), password = _password.text;
      final dav = _dav = remote ? Dav(address, user, password) : null;
      switch (action) {
        case '保存账号':
          await dav!.backups();
          await _storage.write(key: _key, value: jsonEncode([address, user, password]));
          _status = '已连接并安全保存账号';
        case '忘记账号':
          await _storage.delete(key: _key);
          if (!mounted) return;
          _user.clear();
          _password.clear();
          _status = '账号已清除';
        case '同步阅读进度':
          await dav!.sync(widget.library, (done, total) {
            if (mounted) setState(() => _status = '同步 $done / $total');
          });
          _status = '同步完成';
        case '本地恢复':
        case '远程恢复':
          _status = await _restore(dav);
        case '本地备份':
        case '远程备份':
          if (!await _confirm(false) || !mounted) {
            _status = '';
            return;
          }
          final path = await widget.library.backup(portableSettings(widget.settings));
          final file = File(path);
          try {
            if (!mounted) return;
            if (dav == null) {
              await SharePlus.instance.share(ShareParams(files: [XFile(path)], title: 'FunRead 备份'));
              _status = '已生成备份';
            } else {
              await dav.upload(file);
              _status = '上传完成';
            }
          } finally {
            await file.parent.delete(recursive: true);
          }
      }
    } catch (error) {
      _status = '操作失败  $error';
    } finally {
      _dav?.close();
      _dav = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_status.isNotEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: SelectableText(_status)),
            Wrap(
              spacing: 12,
              children: [
                for (final action in ['本地备份', '本地恢复'])
                  OutlinedButton(onPressed: _busy ? null : () => _run(action), child: Text(action)),
              ],
            ),
            const Divider(),
            Text('WebDAV', style: Theme.of(context).textTheme.titleMedium),
            for (final (controller, label) in [(_address, '现有目录地址'), (_user, '账号'), (_password, '应用密码')])
              TextField(
                controller: controller,
                decoration: InputDecoration(labelText: label),
                enabled: !_busy,
                onChanged: controller == _address ? (_) => _password.clear() : null,
                obscureText: controller == _password,
                autocorrect: false,
                enableSuggestions: false,
              ),
            Wrap(
              spacing: 8,
              children: [
                for (final action in ['保存账号', '忘记账号', '同步阅读进度', '远程备份', '远程恢复'])
                  TextButton(onPressed: _busy ? null : () => _run(action), child: Text(action)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
