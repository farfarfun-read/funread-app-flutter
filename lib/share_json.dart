import 'dart:convert';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'app_labels.dart';
import 'direct_link.dart';
import 'file_manager.dart' show pickExportFolder;

const speechEngineFile = 'httpTts.json';

// HttpTTS is a Room entity on Android. Do not serialize local session
// attachments or SQLite's integer representation of its nullable flag.
const _speechFields = {
  'id', 'name', 'url', 'contentType', 'concurrentRate', 'loginUrl', 'loginUi',
  'header', 'jsLib', 'enabledCookieJar', 'loginCheckJs', 'lastUpdateTime',
};

Map<String, dynamic> speechEngineRecord(Map engine) => {
  for (final key in _speechFields)
    if (engine[key] case final value?)
      key: key == 'enabledCookieJar' ? value == true || value == 1 : value,
};

/// The public copy excludes runtime variables and credentials. Keep the local
/// export intact so a private transfer can still restore the original rules.
Uint8List publicSourceJson(Uint8List bytes, {bool speech = false}) {
  final rows = jsonDecode(utf8.decode(bytes));
  if (rows is! List || rows.isEmpty) throw const FormatException('没有可分享的来源');
  for (final row in rows) {
    if (row is! Map || (speech
        ? row['id'] is! int || row['name'] is! String || row['url'] is! String
        : row['bookSourceUrl'] == null && row['sourceUrl'] == null)) {
      throw const FormatException('来源格式无效');
    }
    if (speech) row.removeWhere((key, _) => !_speechFields.contains(key));
    row.removeWhere((key, _) => key.toString().startsWith('#') || const {
      'variable', 'logininfo', 'cookie', 'cookies', 'cookiejar', 'authorization', 'password',
      'accesstoken', 'refreshtoken', 'token', 'apikey', 'privatekey',
    }.contains(key.toString().toLowerCase().replaceAll(RegExp(r'[-_]'), '')));
    row.removeWhere((key, _) => key != 'header' && key.toString().toLowerCase() == 'header');
    final header = row.remove('header');
    if (header == null) continue;
    try {
      final raw = header is String ? jsonDecode(header) : header;
      if (raw is! Map) continue;
      final safe = {
        for (final field in raw.entries)
          if (const {'accept', 'accept-language', 'content-type', 'user-agent'}.contains(field.key.toString().toLowerCase()) &&
              field.value is String && !RegExp(r'[\x00-\x1f]|<js>|@js:|\{\{', caseSensitive: false).hasMatch(field.value))
            field.key: field.value,
      };
      if (safe.isNotEmpty) row['header'] = header is String ? jsonEncode(safe) : safe;
    } on FormatException {
      // An arbitrary header script could embed credentials.
    }
  }
  return utf8.encode(jsonEncode(rows));
}

Future<Uint8List> _publicSourcePayload(Uint8List bytes, bool speech) =>
    Isolate.run(() => publicSourceJson(bytes, speech: speech));

Future<String?> confirmDirectLink(BuildContext context, DirectLinkRule rule, String name, Uint8List bytes) async {
  final test = name == 'test.json';
  final speech = name == speechEngineFile;
  final sources = speech || name == 'bookSource.json' || name == 'exportRssSource.json';
  if (bytes.length > 8 << 20) throw const FormatException('上传的 JSON 文件不能超过 8 MB');
  final payload = sources ? await _publicSourcePayload(bytes, speech) : bytes;
  return rule.upload(name, payload, confirm: (target) async {
    if (!context.mounted) return false;
    final destination = '${target.origin}${target.path}';
    return await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(dialog.label('upload_url', '上传 URL')),
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText(destination),
          Text(rule.summary),
          Text('$name${rule.compress ? '.zip' : ''}'),
          if (target.scheme == 'http') Text(dialog.label('upload_cleartext', '此地址使用未加密的 HTTP 连接。')),
          if (test)
            Text(dialog.label('upload_test_scope', '测试只上传内容为 {} 的示例文件。'))
          else ...[
            if (sources) Text(dialog.label('upload_redaction', '将移除源变量、登录信息和非通用请求头。')),
            Text(dialog.label('upload_public_warning', '链接可能公开访问。请检查规则中的私有地址、密钥或其他个人信息。')),
            TextButton(onPressed: () => showDialog<void>(context: dialog, builder: (preview) => AlertDialog(
              title: Text(preview.label('upload_preview', '上传内容')),
              content: SizedBox(width: 480, child: _JsonPreview(payload)),
              actions: [TextButton(onPressed: () => Navigator.pop(preview), child: Text(preview.label('ok', '确认')))],
            )), child: Text(dialog.label('upload_preview_action', '查看上传内容'))),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('upload_confirm', '确认上传'))),
        ],
      ),
    ) == true;
  });
}

class _JsonPreview extends StatelessWidget {
  const _JsonPreview(this.data);
  final Uint8List data;

  @override
  Widget build(BuildContext context) {
    final text = utf8.decode(data);
    const length = 1024;
    int split(int at) => at < text.length && text.codeUnitAt(at) & 0xfc00 == 0xdc00 ? at - 1 : at;
    return ListView.builder(
      itemCount: (text.length + length - 1) ~/ length,
      itemBuilder: (context, index) => Text(text.substring(
        split(index * length), split(((index + 1) * length).clamp(0, text.length)),
      )),
    );
  }
}

Future<void> exportJson(BuildContext context, Map colors, String name, Uint8List bytes) async {
  String? link, summary;
  final save = await pickExportFolder(context, colors, title: context.label('export', '导出'), upload: () async {
    final rule = await DirectLinkRule.load();
    if (!context.mounted) return;
    link = await confirmDirectLink(context, rule, name, bytes);
    summary = rule.summary;
  });
  if (!context.mounted) return;
  final location = save == null ? link : await save(name, bytes, 'application/json');
  if (!context.mounted || location == null) return;
  final copy = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
    title: Text(dialog.label('export_success', '导出成功')),
    scrollable: true,
    content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (summary != null) Text(summary!),
      TextFormField(
        initialValue: location, readOnly: true, maxLines: null,
        decoration: InputDecoration(hintText: dialog.label('path', '路径')),
      ),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('ok', '确认'))),
    ],
  ));
  if (copy == true) await Clipboard.setData(ClipboardData(text: location));
}

Future<void> shareJson(BuildContext context, String name, Uint8List bytes, String title) async {
  final direct = await showDialog<bool>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: Text(title),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('upload_url', '上传 URL'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.label('share_file', '分享文件'))),
      ],
    ),
  );
  if (!context.mounted || direct == null) return;
  if (!direct) {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'application/json')],
      fileNameOverrides: [name], title: title,
    ));
    return;
  }
  final rule = await DirectLinkRule.load();
  if (!context.mounted) return;
  final link = await confirmDirectLink(context, rule, name, bytes);
  if (!context.mounted || link == null) return;
  final copy = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
    title: Text(dialog.label('export_success', '导出成功')),
    scrollable: true,
    content: SelectableText('${rule.summary}\n\n$link'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('copy_url', '拷贝 URL'))),
      TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('ok', '确认'))),
    ],
  ));
  if (copy == true) await Clipboard.setData(ClipboardData(text: link));
}
