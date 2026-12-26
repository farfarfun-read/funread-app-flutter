import 'dart:typed_data';

import 'api.dart';

// Keep only layouts referenced by this frame. A turn can share a page with the scrolling viewport.
class ReaderPages {
  final _layouts = <int, _Layout>{};

  Float32List cursor(Map frame, Int32List state) {
    final bounds = <double>[for (var i = 0; i < 3; i++) state[i].toDouble()];
    final pages = frame['pages'] as List;
    for (var p = 0; p < pages.length; p++) {
      final page = pages[p];
      final offset = page['offset'] as double;
      if (p > 0 && offset >= state[3]) break;
      final layout = _layouts[page['id']]!;
      final data = layout.data, values = layout.values;
      var row = 3 + data[0] * 5;
      for (var i = 0; i < data[0]; i++) {
        final kind = data[row + 2];
        final block = kind == 8;
        final count = block ? 1 : data[row + 10];
        bounds.addAll([p.toDouble(), i.toDouble(), values[5 + i * 5] + offset,
          values[7 + i * 5] + offset, block || kind & 2 != 0 ? 1.0 : 0.0, count.toDouble()]);
        for (var j = 0; j < count; j++) {
          final at = block ? row + 3 : row + 12 + j * 3;
          bounds.add(values[at]);
          bounds.add(values[at + 1]);
        }
        row += block ? 5 : 11 + 3 * count;
      }
    }
    return Float32List.fromList(bounds);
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
    final marks = page['marks'] as Uint8List?;
    final highlight = page['highlight'] as int;
    var row = 3 + data[0] * 5;
    var image = 0;
    var column = 0;
    for (var i = 0; i < data[0]; i++) {
      final at = 3 + i * 5;
      final top = values[at + 2] + offset;
      final bottom = values[at + 4] + offset;
      final visible = top <= clip[3] && bottom >= clip[1];
      final kind = data[row + 2];
      final block = kind == 8;
      final count = block ? 1 : data[row + 10];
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
        var hits = false;
        if (marks != null && highlight & 2 != 0) {
          for (var j = 0; j < count; j++) {
            if (data[row + 11 + j * 3] >= 0 && marks[column + j] & 1 != 0) {
              hits = true;
              break;
            }
          }
        }
        final style = readerLineStyle(view['optimize'], values[row + 9] != 0, kind & 4 == 0,
          page['message'], values[row + 6] == 0 || view['wordSpacing'], reading, hits,
          view['ink'], view['underline'], false);
        if (style & 1 != 0 || count > 0) {
          lines.add(ReaderLine._(this, row, column, top, values[at + 3] + offset, bottom,
            reading, marks, highlight, style));
        }
      }
      row += block ? 5 : 11 + count * 3;
      column += count;
    }
    assert(row == data.length && image == ids.length && (marks == null || column == marks.length));
  }
}

class ReaderLine {
  ReaderLine._(this._page, this._row, this._column, this.top, this.base, this.bottom,
    this.reading, this._marks, this._highlight, this._style);

  final _Layout _page;
  final int _row, _column, _highlight, _style;
  final Uint8List? _marks;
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
  int flags(int index) => ((_marks?[_column + index] ?? 0) & 1 != 0 ? _highlight : 0) | (reading ? 2 : 0);
  bool get hasSelection => _marks != null && _highlight & 1 != 0;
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
