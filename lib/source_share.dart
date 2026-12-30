import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'app_labels.dart';
import 'qr_actions.dart';
import 'share_json.dart' show speechEngineRecord;

// These are the fields and declaration order of the Android source entities.
// Runtime attachments, cookie stores and editor metadata are never exported.
const _common = [
  'jsLib', 'enabledCookieJar', 'concurrentRate', 'header', 'loginUrl', 'loginUi', 'loginCheckJs', 'coverDecodeJs',
];
const _book = [
  'bookSourceUrl', 'bookSourceName', 'bookSourceGroup', 'bookSourceType', 'bookUrlPattern', 'customOrder',
  'enabled', 'enabledExplore', ..._common, 'bookSourceComment', 'variableComment', 'lastUpdateTime',
  'respondTime', 'weight', 'exploreUrl', 'exploreScreen', 'ruleExplore', 'searchUrl', 'ruleSearch',
  'ruleBookInfo', 'ruleToc', 'ruleContent', 'ruleReview',
];
const _feed = [
  'sourceUrl', 'sourceName', 'sourceIcon', 'sourceGroup', 'sourceComment', 'enabled', 'variableComment',
  ..._common, 'sortUrl', 'singleUrl', 'articleStyle', 'ruleArticles', 'ruleNextPage', 'ruleTitle', 'rulePubDate',
  'ruleDescription', 'ruleImage', 'ruleLink', 'ruleContent', 'contentWhitelist', 'contentBlacklist',
  'shouldOverrideUrlLoading', 'style', 'enableJs', 'loadWithBaseUrl', 'injectJs', 'lastUpdateTime', 'customOrder',
];
const _results = [
  'bookList', 'name', 'author', 'intro', 'kind', 'lastChapter', 'updateTime', 'bookUrl', 'coverUrl', 'wordCount',
];
const _rules = {
  'ruleExplore': _results,
  'ruleSearch': ['checkKeyWord', ..._results],
  'ruleBookInfo': ['init', 'name', 'author', 'intro', 'kind', 'lastChapter', 'updateTime', 'coverUrl', 'tocUrl',
    'wordCount', 'canReName', 'downloadUrls'],
  'ruleToc': ['preUpdateJs', 'chapterList', 'chapterName', 'chapterUrl', 'formatJs', 'isVolume', 'isVip', 'isPay',
    'updateTime', 'nextTocUrl'],
  'ruleContent': ['content', 'title', 'nextContentUrl', 'webJs', 'sourceRegex', 'replaceRegex', 'imageStyle',
    'imageDecode', 'payAction'],
  'ruleReview': ['reviewUrl', 'avatarRule', 'contentRule', 'postTimeRule', 'reviewQuoteUrl', 'voteUpUrl',
    'voteDownUrl', 'postReviewUrl', 'postQuoteUrl', 'deleteUrl'],
};

Map<String, Object> _androidSource(Map draft, bool rss) {
  final values = {
    'customOrder': 0, 'lastUpdateTime': 0, 'enabled': true, 'enabledCookieJar': true,
    if (rss) ...{
      'sourceName': '', 'sourceUrl': '', 'sourceIcon': '', 'articleStyle': 0,
      'enableJs': true, 'loadWithBaseUrl': true, 'singleUrl': false,
    } else ...{
      'bookSourceName': '', 'bookSourceUrl': '', 'bookSourceType': 0,
      'respondTime': 180000, 'weight': 0, 'enabledExplore': true,
    },
    ...draft,
  };
  final record = <String, Object>{};
  for (final field in rss ? _feed : _book) {
    var value = values[field];
    if (value == null) continue;
    final keys = rss ? null : _rules[field];
    if (keys != null) {
      if (value is String && value.trimLeft().startsWith('{')) {
        try {
          value = jsonDecode(value);
        } on FormatException {
          throw const FormatException('来源规则格式无效');
        }
      }
      if (value is Map) {
        record[field] = {
          for (final key in keys)
            if (value[key] != null) key: value[key] is String ? value[key] : jsonEncode(value[key]),
        };
      }
    } else if (value is int && const {
      'enabled', 'enabledExplore', 'enableJs', 'loadWithBaseUrl', 'singleUrl', 'enabledCookieJar',
    }.contains(field)) {
      record[field] = value == 1;
    } else if (value is String || value is num || value is bool) {
      record[field] = value;
    }
  }
  return record;
}

String _sourceText(Object values) => const JsonEncoder.withIndent('  ').convert(values)
    .replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');

String sourceEditorText(Map draft, bool rss) => _sourceText(_androidSource(draft, rss));
String sourceListText(List<Map> published) => _sourceText([
  for (final row in published) _androidSource(row, row['bookSourceUrl'] == null),
]);

enum SourceTransfer { copy, text, qr }

final _sensitive = RegExp(
  r'("(?:header|loginUrl|loginUi|loginCheckJs|jsLib|injectJs|webJs)"\s*:|(?:https?://)[^/\s"]+@|'
  r'(?:file|content)://|/storage/|@js:|<js>|authorization|cookie\s*[:=]|bearer\s+|'
  r'(?:key|token|password|passwd|secret|session|sid|auth|signature|credential|cookie|jwt)(?:\\?")?\s*(?:[:=]|%3d))',
  caseSensitive: false,
);

bool sensitiveSourceText(String text) => _sensitive.hasMatch(text);

Future<void> copySpeechSource(BuildContext context, Map draft, int? id) {
  // Android copies the current draft as an HttpTTS entity, with a millisecond
  // timestamp and the editor's id. Never reuse a pasted id or a local revision.
  final now = DateTime.now().millisecondsSinceEpoch;
  final record = speechEngineRecord({...draft, 'id': id ?? now, 'lastUpdateTime': now});
  record.removeWhere((key, value) => key != 'name' && key != 'url' && value == '');
  return _transfer(context, context.label('speak_engine', '朗读引擎'), _sourceText(record), SourceTransfer.copy);
}

Future<void> transferSource(BuildContext context, Map draft, bool rss, SourceTransfer transfer) {
  final title = rss ? context.label('share_rss_source', '分享 RSS 源') : context.label('share_book_source', '分享书源');
  return _transfer(context, title, sourceEditorText(draft, rss), transfer);
}

Future<void> _transfer(BuildContext context, String title, String json, SourceTransfer transfer) async {
  final share = context.label('share', '分享');
  final copy = transfer == SourceTransfer.copy;
  if (sensitiveSourceText(json)) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(copy ? context.label('copy_source', '拷贝源') : title),
        content: const Text('来源规则可能包含请求头、私有地址或登录凭据。请确认允许接收方查看这些信息。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(copy ? context.label('copy', '复制') : share)),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
  }
  final failure = context.label('can_not_share', '分享失败');
  final tooLong = context.label('text_too_long_qr_error', '文字太多，生成二维码失败');
  try {
    switch (transfer) {
      case SourceTransfer.copy:
        await Clipboard.setData(ClipboardData(text: json));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.label('copy_complete', '已拷贝'))));
        }
      case SourceTransfer.text:
        await SharePlus.instance.share(ShareParams(text: json, title: share, subject: share));
      case SourceTransfer.qr:
        final png = await sourceQrPng(json);
        if (!context.mounted) return;
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png')], fileNameOverrides: const ['qr.png'], title: title,
        ));
    }
  } on FormatException {
    throw FormatException(transfer == SourceTransfer.qr ? tooLong : failure);
  } catch (_) {
    throw FormatException(failure);
  }
}
