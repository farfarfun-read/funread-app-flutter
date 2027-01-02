import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'api.dart';
import 'source_session.dart' show clearSpeechLogin;

const _speechDefaultsVersion = 6;

Future<String> defaultSpeechInput() async {
  final text = await rootBundle.loadString('android/app/src/main/assets/defaultData/httpTTS.json');
  return text.replaceFirst('http://tts.baidu.com/text2audio,', 'https://tts.baidu.com/text2audio,');
}

Future<List<Map>> speechDefaults() async => (jsonDecode(await defaultSpeechInput()) as List).cast<Map>();

/// Upgrade only the unmodified Android template. Other HTTP rules still fail
/// HTTPS validation, even if they have the same id, title or host.
Map compatibleSpeechEngine(Map row, List<Map> defaults) {
  if (row['id'] != -100) return row;
  final baidu = defaults.where((item) => item['id'] == -100).firstOrNull;
  if (baidu == null || row['name'] != baidu['name'] || row['contentType'] != baidu['contentType'] ||
      row['url'] != (baidu['url'] as String).replaceFirst('https://', 'http://') ||
      ![null, 0, false].contains(row['enabledCookieJar']) || ![null, '', '0'].contains(row['concurrentRate']) ||
      ['jsLib', 'header', 'loginUrl', 'loginUi', 'loginCheckJs'].any((key) => (row[key] ?? '') != '')) {
    return row;
  }
  return {...row, 'url': baidu['url']};
}

/// Older Flutter installs had no version marker. Never replace an edited
/// engine, and keep a partially deleted built-in collection as the user left it.
List<List<Map?>> speechDefaultChanges(List<Map> installed, List<Map> defaults, {bool seed = true}) {
  final builtins = installed.where((row) => row['id'] is int && row['id'] < 0);
  if (seed && builtins.isEmpty) return [for (final row in defaults) [null, row]];
  final old = builtins.where((row) => row['id'] == -100).firstOrNull;
  if (old == null) return const [];
  final updated = compatibleSpeechEngine(old, defaults);
  return identical(updated, old) ? const [] : [[old, updated]];
}

/// A restore may bring back the Android endpoint after the one-time install.
/// Keep its published timestamp separate from the new local session revision.
Future<void> upgradeSpeechEngines(Library db, {bool seed = false}) async {
  final changes = speechDefaultChanges(await db.speechEngines(), await speechDefaults(), seed: seed);
  if (changes.isEmpty) return;
  if (changes.first.first case final Map previous) {
    final version = await db.importVersions('httpTts', [previous]);
    changes.single.last!['lastUpdateTime'] = version.single;
  }
  await db.reviewRules('httpTts', changes);
}

Future<String> upgradeRestoredSpeech(Library db, Set<String> excluded) async {
  if (excluded.contains('httpTTS')) return '';
  try {
    await upgradeSpeechEngines(db);
    return '';
  } catch (_) {
    // The merge already committed. Do not report it as a restore failure.
    return ' 未能更新旧版百度朗读地址，请在朗读引擎中检查。';
  }
}

Future<int?> installSpeechDefaults(Library db, Object? version) async {
  if (version is int && version >= _speechDefaultsVersion) return null;
  await upgradeSpeechEngines(db, seed: true);
  return _speechDefaultsVersion;
}

/// Clear credentials only after the whole import commits. A stale or invalid
/// batch must leave the original session usable, including a newer login.
Future<({int saved, bool cleared})> saveImportedSpeech(Library db, List<List<Map?>> pairs) async {
  final saved = await db.reviewRules('httpTts', pairs);
  var cleared = true;
  for (final pair in pairs) {
    final previous = pair.first;
    if (previous == null || (previous['loginUrl'] as String?)?.trim().isNotEmpty != true) continue;
    try {
      await clearSpeechLogin(previous);
    } catch (_) {
      // Revision checks already prevent the replacement from reading it.
      cleared = false;
    }
  }
  return (saved: saved, cleared: cleared);
}
