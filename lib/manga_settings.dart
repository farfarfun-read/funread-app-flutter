import 'dart:convert';

import 'api.dart';

const _json = JsonEncoder.withIndent('  ');

// The first two bits are playback modes and last only for this reading session.
const defaultMangaFlags = 1 << 7;
const savedMangaFlags = 0x3fc;
const androidMangaFlags = {
  'enableMangaEInk': 1 << 2,
  'enableMangaGray': 1 << 3,
  'enableMangaHorizontalScroll': 1 << 4,
  'disableMangaPageAnim': 1 << 5,
  'disableHorizontalPageSnap': 1 << 6,
  'disableMangaScale': 1 << 7,
  'disableClickScroll': 1 << 8,
  'hideMangaTitle': 1 << 9,
};

int mangaOptions(Map settings) => androidMangaFlags.entries.fold(defaultMangaFlags, (flags, entry) =>
    switch (settings[entry.key]) {
      true => flags | entry.value,
      false => flags & ~entry.value,
      _ => flags,
    });

Map _settings(String text) {
  if (text.isEmpty) return const {};
  try {
    final value = jsonDecode(text);
    if (value is Map) return value;
  } on FormatException {
    return const {};
  }
  return const {};
}

List<int> mangaColors(String text) {
  final values = _settings(text);
  return [for (final key in const ['l', 'r', 'g', 'b', 'a'])
    if (values[key] case final num value when value.isFinite) value.toInt().clamp(0, 255) else 0];
}

String mangaColorJson(List<int> values) {
  if (values.every((value) => value == 0)) return '';
  final [light, red, green, blue, alpha] = values;
  return _json.convert({'a': alpha, 'b': blue, 'g': green, 'l': light, 'r': red});
}

// Preserve the Android preference field order when writing backups.
const _footer = {
  'chapter': 'hideChapter', 'chapterLabel': 'hideChapterLabel', 'name': 'hideChapterName',
  'hidden': 'hideFooter', 'page': 'hidePageNumber', 'pageLabel': 'hidePageNumberLabel',
  'ratio': 'hideProgressRatio', 'ratioLabel': 'hideProgressRatioLabel',
};

Map<String, bool> mangaFlags(String text) {
  final values = _settings(text);
  return {
    'center': values['footerOrientation'] == 1,
    for (final entry in _footer.entries)
      entry.key: values[entry.value].toString().toLowerCase() == 'true',
  };
}

String mangaFooterJson(Map<String, bool> flags) => _json.convert({
  'footerOrientation': flags['center']! ? 1 : 0,
  for (final entry in _footer.entries) entry.value: flags[entry.key]!,
});

String mangaLabel(Map<String, bool> flags, Map labels, Map page) => mangaFooterText(
  [for (final key in const ['name', 'page', 'pageLabel', 'chapter', 'chapterLabel', 'ratio', 'ratioLabel'])
    flags[key]!],
  [page['name'], labels['page'], labels['chapter'], labels['progress'], page['ratio']],
  (page['numbers'] as List).cast<int>(),
);
