import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'api.dart';

typedef ReaderHandle = ({int edge, Rect bounds, double lineTop, String label});

// Keep only layouts referenced by this frame. A turn can share a page with the scrolling viewport.
class ReaderPages {
  final _layouts = <int, _Layout>{};

  // Send only the hit back to the host. The layout id guards against a page turn in flight.
  Int32List? hit(Map frame, double x, double y, {bool drag = false}) {
    final clip = frame['clip'] as List;
    y -= frame['decor']['frame'][0] as int;
    if (!drag && (x < clip[0] || x >= clip[2] || y < clip[1] || y >= clip[3])) return null;
    final result = Int32List(4);
    for (final page in frame['pages'] as List) {
      final offset = page['offset'] as double;
      if (page['index'] != 0 && offset >= frame['visibleHeight']) break;
      final layout = _layouts[page['id']];
      if (layout == null || !pageHit(layout.data, result, x, y, offset, drag, page['half'])) return null;
      final row = result[0], column = result[1], count = result[2], image = result[3];
      if (row < 0) continue;
      if (count == 0 || (!drag && column < 0) || (drag && image != 0)) return null;
      return Int32List.fromList([page['id'], page['index'], row, column, image]);
    }
    return null;
  }

  Int32List cursor(Map frame, Int32List state) {
    final pages = frame['pages'] as List;
    var length = 3;
    for (final page in pages) {
      if (page['index'] != 0 && page['offset'] >= state[3]) break;
      length += 3 + _layouts[page['id']]!.data.length;
    }
    final rows = Int32List(length)..setRange(0, 3, state);
    final values = Float32List.sublistView(rows);
    var at = 3;
    for (var p = 0; p < pages.length && at < length; p++) {
      final page = pages[p];
      final layout = _layouts[page['id']]!.data;
      rows[at++] = page['index'] ?? p;
      values[at++] = page['offset'];
      rows[at++] = layout.length;
      rows.setRange(at, at + layout.length, layout);
      at += layout.length;
    }
    return rows;
  }

  void update(Map frame) {
    final added = frame.remove('layouts') as Map;
    for (final entry in added.entries) {
      final pair = entry.value as List;
      _layouts[entry.key] = _Layout(pair[0], pair[1]);
    }
    final used = <int>{};
    for (final view in [frame, frame['neighbor'] as Map?].nonNulls) {
      final lines = <ReaderLine>[];
      view['handles'] = <ReaderHandle>[];
      final images = <Map>[];
      for (final page in view['pages'] as List) {
        final id = page['id'] as int;
        used.add(id);
        _layouts[id]!.read(view, page, lines, images);
      }
      view['lines'] = lines;
      view['images'] = images;
    }
    _layouts.removeWhere((id, _) => !used.contains(id));
  }
}

// Rust sends three page fields and five position fields per row, followed by variable-width rows.
// The two views share storage so converting float bits never rounds a coordinate.
class _Layout {
  _Layout(this.text, this.data) : values = Float32List.sublistView(data);

  final String text;
  final Int32List data;
  final Float32List values;

  void read(Map view, Map page, List<ReaderLine> lines, List<Map> images) {
    final offset = page['offset'] as double;
    final clip = view['clip'] as List;
    final ids = page['images'] as List;
    final range = page['range'] as Int32List?;
    final highlight = page['highlight'] as int;
    final style = view['handleStyle'] as List?;
    var row = 3 + data[0] * 5;
    var image = 0;
    for (var i = 0; i < data[0]; i++) {
      final at = 3 + i * 5;
      final top = values[at + 2] + offset;
      final bottom = values[at + 4] + offset;
      final visible = top <= clip[3] && bottom >= clip[1];
      final kind = data[row + 2];
      final block = kind == 8;
      final count = block ? 1 : data[row + 10];
      if (style != null && range != null && highlight & 1 != 0 && count > 0) {
        for (var edge = 0; edge < 2; edge++) {
          final pos = 1 + edge * 3;
          if (range[0] != range[pos] || i != range[pos + 1].clamp(0, data[0] - 1)) continue;
          final start = edge == 0;
          final col = start && style[3] == true ? -1 : range[pos + 2];
          final index = col >= 0 && col < count ? col : count - 1;
          final left = block ? row + 3 : row + 12 + index * 3;
          final x = values[(start ? col < count : col < 0) ? left : left + 1];
          final size = (style[0] as int).toDouble();
          final header = view['decor']['frame'][0] as int;
          (view['handles'] as List<ReaderHandle>).add((
            edge: edge, label: style[1 + edge] as String, lineTop: top + header,
            bounds: Rect.fromLTWH(start ? x - size : x, bottom + header, size, size),
          ));
        }
      }
      if (block || kind & 4 != 0) {
        for (var j = 0; j < count; j++) {
          final index = block ? row + 3 : row + 12 + j * 3;
          if (!block && data[index - 1] >= 0) continue;
          final id = ids[image++];
          if (visible) {
            images.add({
              'id': id, 'left': values[index], 'top': top, 'block': block,
              'width': values[index + 1] - values[index], 'height': bottom - top,
            });
          }
        }
      }
      if (visible && !block) {
        final reading = i >= page['first'] && i <= page['last'];
        var first = 0, last = -1;
        if (range != null) {
          final page = range[0];
          if (page >= range[1] && page <= range[4] &&
              (page != range[1] || i >= range[2]) && (page != range[4] || i <= range[5])) {
            if (page == range[1] && i == range[2]) first = range[3].clamp(0, count);
            last = page == range[4] && i == range[5] ? range[6].clamp(-1, count - 1) : count - 1;
          }
        }
        var hits = false;
        if (highlight & 2 != 0) {
          for (var j = first; j <= last; j++) {
            if (data[row + 11 + j * 3] >= 0) {
              hits = true;
              break;
            }
          }
        }
        final style = readerLineStyle(view['optimize'], values[row + 9] != 0, kind & 4 == 0,
          page['message'], values[row + 6] == 0 || view['wordSpacing'], reading, hits,
          view['ink'], view['underline'], false);
        if (style & 1 != 0 || count > 0) {
          lines.add(ReaderLine._(this, row, top, values[at + 3] + offset, bottom,
            reading, first, last, highlight, style));
        }
      }
      row += block ? 5 : 11 + count * 3;
    }
    assert(row == data.length && image == ids.length);
  }
}

class ReaderLine {
  ReaderLine._(this._page, this._row, this.top, this.base, this.bottom,
    this.reading, this._first, this._last, this._highlight, this._style);

  final _Layout _page;
  final int _row, _first, _last, _highlight, _style;
  final double top, base, bottom;
  final bool reading;

  bool get title => _page.data[_row + 2] & 1 != 0;
  bool get whole => _style & 1 != 0;
  int get underline => _style >> 1;
  int get count => _page.data[_row + 10];
  int get _start {
    final start = _page.data[_row];
    return start < 0 ? ~start : start;
  }

  int get _indent => _page.values[_row + 5].toInt();
  double get indentWidth => _page.values[_row + 4];
  double get x => _page.values[_row + 3];
  double get words => _page.values[_row + 6];
  double get extra => _page.values[_row + 7];
  double get offset => _page.values[_row + 8];
  double left(int index) => _page.values[_row + 12 + 3 * index];
  double right(int index) => _page.values[_row + 13 + 3 * index];
  int flags(int index) => (index >= _first && index <= _last ? _highlight : 0) | (reading ? 2 : 0);
  bool get hasSelection => _first <= _last && _highlight & 1 != 0;
  int _end(int index) => _page.data[_row + 11 + 3 * index];

  String get text {
    final size = _page.data[_row + 1];
    return _indent >= size ? '' : _page.text.substring(_start + _indent, _start + size);
  }

  String? word(int index) {
    final end = _end(index);
    if (end < 0) return null;
    if (index < _indent) return '　';
    final prior = index == 0 ? 0 : _end(index - 1);
    return _page.text.substring(_start + (prior < 0 ? ~prior : prior), _start + end);
  }
}
