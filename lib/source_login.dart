import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'app_labels.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'source_session.dart';
import 'source_reader.dart' show loginPost, scriptQuery, scriptSource, scriptUri, sourceButtonStyle, sourceWebUserAgent,
    submitLogin, verificationImage;
import 'verification.dart';

import 'notice.dart';
import 'reader_theme.dart';
import 'source_buttons.dart';

class SourceLoginFields extends StatefulWidget {
  const SourceLoginFields({super.key, required this.config, required this.action});
  final Map config;
  final Future<void> Function(String, Map?) action;

  @override
  State<SourceLoginFields> createState() => _LoginState();
}

class _LoginState extends State<SourceLoginFields> {
  final _fields = <TextEditingController?>[];
  @override
  void initState() {
    super.initState();
    final config = widget.config;
    for (final row in config['rows']) {
      final input = row['type'] == 'text' || row['type'] == 'password';
      _fields.add(input ? TextEditingController(text: row['value']) : null);
    }
  }

  Future<void> _send([int? index]) => widget.action(index == null ? 'submit' : 'button', {
    'values': [for (final field in _fields) field?.text],
    'index': ?index,
  });

  @override
  void dispose() {
    for (final field in _fields) {
      field?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    final labels = config['labels'];
    return ReaderTheme(
      config: config,
      child: Center(
        child: Material(
          color: Color(config['background']),
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: kToolbarHeight,
                child: AppBar(
                  primary: false,
                  elevation: 5,
                  automaticallyImplyLeading: false,
                  title: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                  actions: [
                    IconButton(tooltip: labels['ok'], onPressed: _send, icon: const Icon(Icons.check)),
                    PopupMenuButton<String>(
                      tooltip: labels['more'],
                      onSelected: (key) => widget.action(key, null),
                      itemBuilder: (_) => [
                        for (final key in ['header', 'remove', 'log'])
                          if (labels[key] != null) PopupMenuItem(value: key, child: Text(labels[key])),
                      ],
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 11, 3, 3),
                    child: LayoutBuilder(
                      builder: (context, bounds) {
                        final controls = <Widget>[];
                        final buttons = <Map>[];
                        void flush() {
                          if (buttons.isEmpty) return;
                          controls.add(
                            sourceButtons(
                              context,
                              bounds.maxWidth,
                              buttons,
                              text,
                              (row) => _send(row['index']),
                              loginColor: Color(config['button']),
                              pressed: Color(config['pressed']),
                            ),
                          );
                          buttons.clear();
                        }

                        for (final row in config['rows']) {
                          if (row['type'] == 'button') {
                            buttons.add(row);
                            continue;
                          }
                          final secret = row['type'] == 'password';
                          if (!secret && row['type'] != 'text') continue;
                          flush();
                          final index = row['index'] as int;
                          controls.add(
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
                              child: TextFormField(
                                key: ValueKey(index),
                                controller: _fields[index],
                                obscureText: secret,
                                autocorrect: false,
                                enableSuggestions: !secret,
                                enableIMEPersonalizedLearning: !secret,
                                maxLines: secret ? 1 : null,
                                cursorColor: accent,
                                style: TextStyle(fontSize: 18, height: 1.17, color: text, letterSpacing: 0),
                                decoration: ruleInput(row['title'], accent),
                              ),
                            ),
                          );
                        }
                        flush();
                        return Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: controls);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WebLoginActions extends StatelessWidget {
  const WebLoginActions({super.key, required this.config, required this.action});
  final Map config;
  final void Function(String, Map?) action;

  @override
  Widget build(BuildContext context) {
    void send(String name, [Map? data]) => this.action(name, data);
    final dimensions = config['dimensions'] as List;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final top = (dimensions[0] as int) / pixelRatio;
    final height = (dimensions[1] as int) / pixelRatio;
    final login = config['login'] == true;
    final progress = config['progress'] as int;
    final notice = config['notice'] as Map?;
    final primary = config['ink'] == true ? Colors.white : Color(config['primary']);
    final foreground = readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white;
    final star = config['star'];
    final width = dimensions[2] as int;
    final speech = config['playing'] == true ? 'stop' : 'read';
    Widget action(String label, String icon, String method) => IconButton(
      tooltip: config['labels'][label],
      icon: config[icon] == null
          ? Icon(switch (icon) {
              'check' => Icons.check,
              'refresh' => Icons.refresh,
              'save' => Icons.star_outline,
              'saved' => Icons.star,
              'share' => Icons.share,
              'stop' => Icons.stop,
              _ => Icons.record_voice_over,
            }, color: foreground)
          : Image.memory(config[icon], width: 24, height: 24, color: foreground),
      onPressed: () => send(method),
    );
    final buttons = Row(
      children: [
        if (!login)
          SizedBox(
            width: 56,
            child: BackButton(color: foreground, onPressed: () => send('back')),
          ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  config['title'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: foreground, fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: 0),
                ),
              ),
              if ((config['subtitle'] as String?)?.isNotEmpty == true)
                Flexible(
                  child: Text(
                    config['subtitle'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: foreground, fontSize: 14, letterSpacing: 0),
                  ),
                ),
            ],
          ),
        ),
        if (star == null)
          action('ok', 'check', 'confirm')
        else ...[
          action('refresh', 'refresh', 'refresh'),
          if (star != '') action(star, star, 'favorite'),
          if (width >= 360) action('share', 'share', 'share'),
          if (width >= 500) action(speech, speech, 'speech'),
        ],
        if (!login)
          IconButton(
            tooltip: config['labels']['more'],
            icon: Icon(Icons.more_vert, color: foreground),
            onPressed: () => send('more'),
          ),
      ],
    );
    return Stack(
      children: [
        if (height > 0) ...[
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + height,
            child: Material(
              color: primary,
              elevation: (config['elevation'] as num).toDouble(),
              child: Padding(
                padding: EdgeInsets.only(top: top),
                child: buttons,
              ),
            ),
          ),
          if (config['ink'] == true)
            Positioned(
              top: top + height - 1,
              left: 0,
              right: 0,
              height: 1,
              child: const ColoredBox(color: Color(0x66666666)),
            ),
        ],
        if (progress > 0 && progress < 100)
          Positioned(
            top: height > 0 ? top + height : 0,
            left: 0,
            right: 0,
            height: 1,
            child: FractionallySizedBox(
              widthFactor: progress / 100,
              alignment: Alignment.centerLeft,
              child: ColoredBox(color: Color(config['accent'])),
            ),
          ),
        if (notice != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.viewInsetsOf(context).bottom,
            child: ReaderNotice(
              key: ValueKey(notice['id']),
              message: notice['text'],
              label: notice['label'],
              onTop: (y) => send('noticeTop', {'id': notice['id'], 'top': y}),
              accept: () => send('accept', {'id': notice['id']}),
              close: () => send('dismiss', {'id': notice['id']}),
            ),
          ),
      ],
    );
  }
}

List<Map> loginRows(Object? raw) {
  if (raw is String) {
    if (raw.trim().isEmpty || raw.length > 65536) return [];
    try {
      raw = jsonDecode(raw);
    } on FormatException {
      return [];
    }
  }
  if (raw is! List || raw.length > 32) return [];
  final rows = <Map>[];
  for (final item in raw.whereType<Map>()) {
    final title = item['name'];
    final type = item['type'] ?? 'text';
    if (title is! String || title.isEmpty || title.length > 80 || !['password', 'text', 'button'].contains(type)) {
      continue;
    }
    final style = item['style'];
    rows.add({
      'index': rows.length,
      'title': title,
      'type': type,
      'value': '',
      if (item['action'] is String) 'action': item['action'],
      ...sourceButtonStyle(style),
    });
  }
  return rows;
}

const _verification = 'verification:';

void _validateLoginSteps(Map source, Iterable addresses) {
  var images = 0, posts = 0;
  for (final String address in addresses) {
    if (address.startsWith(_verification)) {
      if (++images > 1) throw const FormatException('验证码请求重复');
      scriptUri(address.substring(_verification.length), source);
    } else {
      if (++posts > 3) throw const FormatException('登录请求次数超限');
      loginPost(source, address);
    }
  }
}

String loginCookie(Map source, List<Map> rows, List values, int? button, {Map? replies}) {
  final origin = loginOrigin(source);
  final fields = {
    for (final (index, row) in rows.indexed)
      if (row['type'] != 'button') row['title']: values[index],
  };
  if (jsonEncode(fields).length > 16384) throw const FormatException('登录信息过长');
  final script = (source['loginUrl'] as String).trim()
      .replaceFirst(RegExp(r'^(@js:|<js>)', caseSensitive: false), '')
      .replaceFirst(RegExp(r'</js>$', caseSensitive: false), '');
  final action = button == null ? 'login();' : rows[button]['action'];
  if (action is! String || action.isEmpty) throw const FormatException('未设置按钮动作');
  try {
    // Every outbound step is replayed with its exact approved request and response.
    final header = sourceScript('''
      let loginHeader;
      globalThis.java = Object.freeze({...java,
        getVerificationCode(url) { return java.ajax('$_verification'+String(url)); },
        post(url,body,headers) {
        const text = java.ajax(String(url)+','+JSON.stringify({method:'POST',body,headers:headers ?? {}}));
        return Object.freeze({body:()=>text, toString:()=>text});
      }});
      source.getLoginInfo = () => JSON.stringify(result);
      source.getLoginInfoMap = () => {
        if (!Object.hasOwn(result,'get')) Object.defineProperty(result,'get',{
          value: key => Object.hasOwn(result,key) ? result[key] : null
        });
        return result;
      };
      source.putLoginHeader = value => loginHeader = typeof value === 'string' ? JSON.parse(value) : value;
      $script
      $action
      ;loginHeader
    ''', {
      'source': scriptSource(source),
      'result': fields,
      'baseUrl': origin.toString(),
    }, library: source['jsLib'] ?? '', replies: replies ?? const {}, query: scriptQuery);
    if (header is Map && header.length == 1) {
      return cookieHeader(header['Cookie'] ?? header['cookie']);
    }
  } on ScriptRequest catch (request) {
    if (replies != null) {
      try {
        _validateLoginSteps(source, [...replies.keys, request.address]);
      } catch (_) {
        throw const FormatException('来源登录请求无效或次数超限');
      }
      rethrow;
    }
  } catch (_) {
    // Script errors and ajax arguments can contain passwords.
  }
  throw const FormatException('来源未生成有效 Cookie，请检查输入或改用手动登录');
}

Future<String> _formCookie(Map source, List<Map> rows, List values, int? button, Map replies) =>
    Isolate.run(() => loginCookie(source, rows, values, button, replies: replies));

Future<String?> _confirmedCookie(BuildContext context, Map source, List<Map> rows, List values, int? button) async {
  final replies = <String, String>{};
  var remaining = 4 << 20;
  while (context.mounted) {
    try {
      return await _formCookie(source, rows, values, button, replies);
    } on ScriptRequest catch (request) {
      if (!context.mounted) return null;
      final image = request.address.startsWith(_verification);
      if (replies.containsKey(request.address)) throw const FormatException('登录请求重复');
      final allowed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(image ? '加载图片验证码？' : '提交第 ${replies.length + 1} 步登录表单？'),
          content: Text(image
              ? '来源脚本请求访问 ${loginOrigin(source)} 获取图片，地址可能包含表单数据。仅在信任该来源时继续。'
              : '来源脚本请求将表单内容（可能包含密码）发送至 ${loginOrigin(source)}。本次仅允许一次 HTTPS POST，不跟随重定向。后续步骤需重新确认。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(image ? '加载一次' : '提交一次')),
          ],
        ),
      );
      if (allowed != true || !context.mounted) return null;
      try {
        if (image) {
          final bytes = await verificationImage(source, request.address.substring(_verification.length));
          if (!context.mounted) return null;
          final code = await showDialog<String>(
            context: context,
            builder: (_) => VerificationPanel(origin: loginOrigin(source).toString(), image: bytes),
          );
          if (code == null) return null;
          replies[request.address] = code;
          continue;
        }
        final reply = await submitLogin(source, request.address);
        remaining -= reply.length;
        if (remaining < 0) throw const FormatException('登录响应过大');
        replies[request.address] = reply;
      } catch (_) {
        throw const FormatException('登录失败，请检查账号或改用网页登录');
      }
    }
  }
  return null;
}

String _loginTitle(BuildContext context, Map source, Uri origin) {
  final name = (source['bookSourceName'] ?? source['sourceName'] ?? '').toString().trim();
  return context.label('login_source', '登录 %s').replaceFirst('%s', name.isEmpty ? origin.host : name);
}

bool _sameSite(Uri origin, Uri? target) => target != null && target.scheme == 'https' &&
    target.host.isNotEmpty && target.userInfo.isEmpty && target.origin == origin.origin;

Uri? _loginLink(Map source, Uri origin, String address) {
  try {
    final String base = source['bookSourceUrl'] ?? source['sourceUrl'];
    final target = Uri.parse(base.split(',').first).resolve(address.trim());
    if (_sameSite(origin, target)) return target;
  } on FormatException {
    // A malformed login link must not prevent local session management.
  }
  return null;
}

Future<void> _showLoginHeader(BuildContext context, Map source, Uri origin, {Map? aliyun}) async {
  // Only this user-initiated view may read the current source's saved cookie.
  // Never insert it into the form, a script, or a WebView.
  final active = {...source, #session: true};
  Future<String?> readHeader() async {
    if (aliyun != null) return (await AliyunSpeech.read(aliyun))?.loginHeader;
    final cookie = await sourceCookie(active, origin);
    return cookie == null ? null : jsonEncode({'Cookie': cookie});
  }
  final header = await readHeader();
  if (!context.mounted) return;
  final name = aliyun != null ? 'X-NLS-Token' : 'Cookie';
  var visible = false;
  final copy = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(builder: (_, update) => AlertDialog(
      title: Text(context.label('login_header', '登录头')),
      scrollable: true,
      content: Text(header == null ? '尚未登录' : visible ? header : '$name ••••••\n登录头可用于登录，请勿分享。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('close', '关闭'))),
        if (header != null)
          TextButton(onPressed: () => update(() => visible = !visible), child: Text(visible ? '隐藏' : '显示')),
        if (visible)
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('copy_text', '拷贝内容'))),
      ],
    )),
  );
  if (copy != true || header == null || !context.mounted) return;
  if (await readHeader() != header) throw const FormatException('登录状态已过期或变更');
  if (context.mounted) await Clipboard.setData(ClipboardData(text: header));
}

Future<void> showSpeechLogin(BuildContext context, Map engine, {bool ifNeeded = false}) async {
  final source = speechLoginSource(engine);
  if (source == null) throw const FormatException('登录url不能为空');
  if (await AliyunSpeech.matches(engine)) {
    if (ifNeeded && await AliyunSpeech.read(engine) != null) return;
    if (context.mounted) await showSourceLogin(context, source, aliyun: engine);
    return;
  }
  if ((source['loginUrl'] as String).contains('JavaImporter')) {
    throw const FormatException('此登录脚本需要 Java 扩展，请使用内置规则');
  }
  if (ifNeeded && await sourceCookie(source, loginOrigin(source)) != null) return;
  if (context.mounted) await showSourceLogin(context, source);
}

Future<void> manageSpeechLogin(BuildContext context, Map? engine, String action) async {
  if (action == 'log') {
    await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
    ));
    return;
  }
  if (engine == null) throw const FormatException('尚未登录');
  if (action == 'remove') return clearSpeechLogin(engine);
  final source = speechLoginSource(engine);
  if (source == null) throw const FormatException('尚未登录');
  final trusted = await AliyunSpeech.matches(engine);
  if (context.mounted) await _showLoginHeader(context, source, loginOrigin(source), aliyun: trusted ? engine : null);
}

Future<void> showSourceLogin(BuildContext context, Map source, {Map? aliyun}) async {
  final origin = loginOrigin(source);
  if (![true, 1].contains(source['enabledCookieJar'])) throw const FormatException('请先在来源编辑页启用 Cookie');
  final String login = (source['loginUrl'] ?? '').trim();
  final scripted = login.contains(RegExp(
    r'^(@js:|<js>)|function\s+login\s*\(|(?:^|[;\r\n}])\s*(?:(?:let|const|var)\s+)?login\s*=\s*(?:function|\()',
    caseSensitive: false,
  ));
  final rows = scripted ? loginRows(source['loginUi']) : <Map>[];
  final uri = login.isEmpty || scripted ? origin : _loginLink(source, origin, login);
  final method = aliyun != null ? 'aliyun' : await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('登录到来源'),
      scrollable: true,
      content: Text('$origin\n\n请确认网站可信。仅为当前来源保存 Cookie，最长 7 天。网页登录会使用系统 WebView 的网站数据。'
          '${rows.isEmpty ? '' : '\n来源表单会把输入交给来源脚本生成 Cookie。仅使用可信脚本，不保存表单内容。'}'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.pop(dialog, 'manual'), child: const Text('输入 Cookie')),
        if (rows.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(dialog, 'form'), child: const Text('来源表单')),
        if (uri != null) FilledButton(onPressed: () => Navigator.pop(dialog, 'web'), child: const Text('网页登录')),
      ],
    ),
  );
  if (method == null || !context.mounted) return;
  if (method == 'web' && uri != null) {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _LoginPage(source, uri)));
    return;
  }
  var submitting = false;
  final theme = Theme.of(context), colors = theme.colorScheme;
  await showDialog<void>(
    context: context,
    builder: (dialog) => Padding(padding: const EdgeInsets.all(16), child: SourceLoginFields(
      config: {
        'title': _loginTitle(dialog, source, origin),
        'labels': {
          'ok': dialog.label('ok', '确认'), 'more': '更多',
          'header': dialog.label('show_login_header', '查看登录头'),
          'remove': dialog.label('del_login_header', '删除登录头'),
          'log': dialog.label('log', '日志'),
        },
        'text': colors.onSurface.toARGB32(),
        'background': colors.surface.toARGB32(),
        'primary': theme.primaryColor.toARGB32(),
        'accent': colors.primary.toARGB32(),
        'button': 0x63acacac,
        'pressed': 0x63858585,
        'rows': method == 'aliyun' ? [
          for (final row in rows) {...row, if (row['title'] == 'AccessKeySecret') 'type': 'password'},
        ] : method == 'form' ? rows : const [
          {'index': 0, 'type': 'password', 'title': 'Cookie', 'value': ''},
        ],
      },
      action: (action, data) async {
        if (submitting) return;
        submitting = true;
        try {
          if (action == 'header') {
            await _showLoginHeader(dialog, source, origin, aliyun: aliyun);
            return;
          }
          if (action == 'log') {
            await Navigator.push<void>(dialog, MaterialPageRoute(
              builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
            ));
            return;
          }
          if (action == 'remove') {
            if (aliyun != null) {
              await clearSpeechLogin(aliyun);
            } else {
              await saveSession(source, null);
            }
            return;
          }
          final List values = data!['values'];
          final int? button = data['index'];
          if (aliyun != null) {
            final accepted = await showDialog<bool>(
              context: dialog,
              builder: (alert) => AlertDialog(
                title: const Text('登录阿里云语音'),
                scrollable: true,
                content: const Text('仅向阿里云上海节点 nls-meta.cn-shanghai.aliyuncs.com 提交访问密钥 ID 和签名，'
                    '用于申请临时令牌。访问密钥不会保存。应用标识和令牌加密保存在本机，仅供本引擎合成朗读使用。'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(alert), child: Text(alert.label('cancel', '取消'))),
                  FilledButton(onPressed: () => Navigator.pop(alert, true), child: Text(alert.label('login', '登录'))),
                ],
              ),
            );
            if (accepted != true || !dialog.mounted) return;
            await AliyunSpeech.login(aliyun, values, current: () => dialog.mounted && ModalRoute.isCurrentOf(dialog) == true);
            if (dialog.mounted) Navigator.pop(dialog);
            return;
          }
          if (method == 'form' && button == null && rows.every((row) => row['type'] == 'button')) {
            Navigator.pop(dialog);
            return;
          }
          final link = button == null ? null : rows[button]['action'];
          if (link is String && RegExp(r'^https?://', caseSensitive: false).hasMatch(link)) {
            final target = _loginLink(source, origin, link);
            if (target == null) throw const FormatException('仅允许打开本站登录地址');
            await Navigator.push<void>(dialog, MaterialPageRoute(builder: (_) => _LoginPage(source, target)));
            return;
          }
          final String? cookie = method == 'form'
              ? await _confirmedCookie(dialog, source, rows, values, button)
              : values[0];
          if (!dialog.mounted || cookie == null) return;
          await saveSession(source, cookie);
          if (dialog.mounted) Navigator.pop(dialog);
        } catch (e, stack) {
          if (aliyun == null) diagnostics.record('来源登录', e, stack);
          if (dialog.mounted) {
            await showDialog<void>(
              context: dialog,
              builder: (alert) => AlertDialog(
                title: Text(action == 'header' ? '读取登录头失败' : '保存失败'),
                content: Text(e is FormatException ? e.message : '无法访问登录信息'),
                actions: [TextButton(onPressed: () => Navigator.pop(alert), child: const Text('关闭'))],
              ),
            );
          }
        } finally {
          submitting = false;
        }
      },
    )),
  );
}

class _LoginPage extends StatefulWidget {
  const _LoginPage(this.source, this.uri);
  final Map source;
  final Uri uri;
  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  final controller = WebViewController();
  int progress = 0;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  bool allowed(String? value) => _sameSite(widget.uri, Uri.tryParse(value ?? ''));

  Future<void> _start() async {
    try {
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              allowed(request.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
          onProgress: (v) {
            if (mounted) setState(() => progress = v);
          },
          onWebResourceError: (e) {
            if (mounted && e.isForMainFrame == true) setState(() => error = e.description);
          },
        ),
      );
      await controller.setUserAgent(sourceWebUserAgent(widget.source));
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (mounted) await controller.loadRequest(widget.uri);
    } catch (_) {
      if (mounted) setState(() => error = '无法打开来源登录页');
    }
  }

  Future<void> confirm() async {
    if (saving) return;
    saving = true;
    try {
      if (progress != 100 || error != null || !allowed(await controller.currentUrl())) {
        throw const FormatException('请先完成本站登录');
      }
      if (!mounted) return;
      final cookies = await WebViewCookieManager().getCookies(domain: loginOrigin(widget.source).resolve('/'));
      if (!mounted || progress != 100 || error != null || !allowed(await controller.currentUrl())) return;
      if (!mounted) return;
      await saveSession(widget.source, cookies.map((c) => '${c.name}=${c.value}').join('; '));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e is FormatException ? e.message : '无法保存来源登录状态')));
      }
    } finally {
      saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: kToolbarHeight,
              child: WebLoginActions(
                config: {
                  'title': _loginTitle(context, widget.source, widget.uri),
                  'login': true,
                  'dimensions': [
                    0,
                    (kToolbarHeight * MediaQuery.devicePixelRatioOf(context)).round(),
                    MediaQuery.sizeOf(context).width.round(),
                  ],
                  'progress': progress,
                  'primary': theme.primaryColor.toARGB32(),
                  'accent': theme.colorScheme.primary.toARGB32(),
                  'labels': const {'ok': '确认登录'},
                  'elevation': 2.0,
                },
                action: (_, _) => confirm(),
              ),
            ),
            Expanded(
              child: error == null ? WebViewWidget(controller: controller) : Center(child: Text(error!)),
            ),
          ],
        ),
      ),
    );
  }
}
