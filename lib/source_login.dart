import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'source_session.dart';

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

Future<void> showSourceLogin(BuildContext context, Map source) async {
  final origin = loginOrigin(source);
  if (![true, 1].contains(source['enabledCookieJar'])) throw const FormatException('请先在来源编辑页启用 Cookie');
  final String login = (source['loginUrl'] ?? '').trim();
  final scripted = login.contains(RegExp(r'[@<]js', caseSensitive: false));
  final uri = login.isEmpty || scripted ? origin : origin.resolve(login);
  final web =
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      uri.origin == origin.origin &&
      !scripted;
  final method = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('登录到来源'),
      scrollable: true,
      content: Text('$origin\n\n请确认网站可信。仅为当前来源保存 Cookie，最长 7 天。网页登录会使用系统 WebView 的网站数据。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.pop(dialog, 'manual'), child: const Text('输入 Cookie')),
        if (web) FilledButton(onPressed: () => Navigator.pop(dialog, 'web'), child: const Text('网页登录')),
      ],
    ),
  );
  if (method == null || !context.mounted) return;
  if (method == 'web') {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _LoginPage(source, uri)));
    return;
  }
  final theme = Theme.of(context), colors = theme.colorScheme;
  await showDialog<void>(
    context: context,
    builder: (dialog) => SourceLoginFields(
      config: {
        'title': origin.host,
        'labels': const {'ok': '保存', 'more': '更多', 'remove': '清除登录'},
        'text': colors.onSurface.toARGB32(),
        'background': colors.surface.toARGB32(),
        'primary': theme.primaryColor.toARGB32(),
        'accent': colors.primary.toARGB32(),
        'rows': const [
          {'index': 0, 'type': 'password', 'title': 'Cookie', 'value': ''},
        ],
      },
      action: (action, data) async {
        try {
          await saveSession(source, action == 'remove' ? null : data!['values'][0]);
          if (dialog.mounted) Navigator.pop(dialog);
        } catch (e) {
          if (dialog.mounted) {
            await showDialog<void>(
              context: dialog,
              builder: (alert) => AlertDialog(
                title: const Text('保存失败'),
                content: Text(e is FormatException ? e.message : '无法写入安全存储'),
                actions: [TextButton(onPressed: () => Navigator.pop(alert), child: const Text('关闭'))],
              ),
            );
          }
        }
      },
    ),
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

  bool allowed(String? value) {
    final next = Uri.tryParse(value ?? '');
    return next != null && next.scheme == 'https' && next.userInfo.isEmpty && next.origin == widget.uri.origin;
  }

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
      if (!allowed(await controller.currentUrl())) throw const FormatException('请先完成本站登录');
      final cookies = await WebViewCookieManager().getCookies(domain: loginOrigin(widget.source).resolve('/'));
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
                  'title': '登录 ${widget.uri.host}',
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
