import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show TextRange;

import 'reading_settings.dart' show ReadingText;

// Ordinals refer to non-overlapping matches within the heading or the body.
// Rules enabled in the reader may shift the same occurrence relative to search.
typedef BookHit = ({
  int chapter,
  String url,
  String title,
  bool heading,
  int ordinal,
  int position,
  String before,
  String after,
});

typedef _Group = ({int chapter, String url, int count, BookHit Function(int) read});

// A frequent word can occur many thousands of times. Keep dense hits as
// pairs of UTF-16 offsets, and build snippets only for visible list rows.
class BookHits {
  final _groups = <(int, _Group)>[];
  int _length = 0;
  int get length => _length;
  bool get isEmpty => length == 0;
  bool get isNotEmpty => length != 0;

  void _add(_Group group) {
    _groups.add((_length, group));
    _length += group.count;
  }

  void addAll(BookHits other) {
    for (final (_, group) in other._groups) {
      _add(group);
    }
  }

  void clear() {
    _groups.clear();
    _length = 0;
  }

  bool everyChapter(bool Function(int, String) test) =>
      _groups.every((item) => test(item.$2.chapter, item.$2.url));

  BookHit operator [](int index) {
    RangeError.checkValidIndex(index, this, 'index', length);
    var low = 0, high = _groups.length;
    while (low + 1 < high) {
      final middle = (low + high) ~/ 2;
      if (_groups[middle].$1 <= index) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final (start, group) = _groups[low];
    return group.read(index - start);
  }
}

class BookMatches {
  const BookMatches(this.query, this.hits, this.selected, this.useReplace);
  final String query;
  final BookHits hits;
  final int selected;
  final bool useReplace;

  BookHit get current => hits[selected];
  BookMatches select(int index) => BookMatches(query, hits, index, useReplace);

  BookMatches? visibleIn(List<Map> chapters) {
    final visible = {for (final row in chapters) row['index']: row['url']};
    final kept = BookHits();
    int? next;
    for (final (first, group) in hits._groups) {
      if (visible[group.chapter] != group.url) continue;
      if (selected >= first && selected < first + group.count) next = kept.length + selected - first;
      kept._add(group);
    }
    return next == null ? null : BookMatches(query, kept, next, useReplace);
  }

  // Match in converted text but return original UTF-16 boundaries, including
  // conversions where one BMP character becomes a supplementary character.
  TextRange? locate(ReadingText visible) {
    final match = query.allMatches(visible.text).skip(current.ordinal).firstOrNull;
    if (match == null) return null;
    return TextRange(start: visible.original(match.start), end: visible.original(match.end));
  }
}

BookHits searchChapterMatches({
  required Map row,
  required String title,
  required ReadingText body,
  required String query,
}) {
  final hits = BookHits();
  if (query.isEmpty) return hits;
  final prefix = body.text.trim() == title || title.isEmpty ? '' : '$title\n';
  final text = '$prefix${body.text}';
  final matches = query.allMatches(text);
  final count = matches.length;
  if (count == 0) return hits;
  final offsets = Uint32List(count * 2);
  var headings = 0;
  for (final (i, match) in matches.indexed) {
    offsets[i * 2] = match.start;
    if (match.start < prefix.length) {
      headings++;
    } else {
      offsets[i * 2 + 1] = body.original(match.start - prefix.length);
    }
  }
  final int chapter = row['index'];
  final String url = row['url'];
  BookHit read(int i) {
    final at = offsets[i * 2], right = at + query.length;
    final heading = i < headings;
    var start = max(0, at - 20), end = min(text.length, right + 20);
    if (start > 0 && text.codeUnitAt(start) & 0xfc00 == 0xdc00) start--;
    if (end < text.length && text.codeUnitAt(end) & 0xfc00 == 0xdc00) end++;
    return (
      chapter: chapter,
      url: url,
      title: title,
      heading: heading,
      ordinal: heading ? i : i - headings,
      position: offsets[i * 2 + 1],
      before: text.substring(start, at),
      after: text.substring(right, end),
    );
  }
  // A rare hit in a long chapter only needs its two short snippets.
  final lookup = text.length > 96 * count ? List<BookHit>.generate(count, read, growable: false).elementAt : read;
  hits._add((chapter: chapter, url: url, count: count, read: lookup));
  return hits;
}
