part of 'source_reader.dart';

// Jsoup extensions used by book and RSS rules. Ordinary CSS still goes straight
// to package:html. Evaluate extensions on the same nodes, never annotate the DOM.
final _extendedCss = RegExp(
  r':(?:has|not|is|contains(?:Own|Data|WholeText|WholeOwnText)?|matches(?:Own|WholeText|WholeOwnText)?|eq|lt|gt|nth-(?:last-)?(?:child|of-type))\('
  r'|:(?:only|first|last)-of-type\b|:empty\b|\[[^\]]*?(?:~=|!=)|\[\^|^\s*[>+~]',
  caseSensitive: false,
);
final _pseudo = RegExp(r':([\w-]+)(\()?');
final _attribute = RegExp(r'^\s*([^\s=!~]+)\s*([~!])=\s*(.+?)\s*$', dotAll: true);
final _nth = RegExp(r'^([+-]?\d*)n([+-]\d+)?$');

int _cssEnd(String path, int open) {
  final ends = <String>[];
  var quote = '';
  for (var i = open; i < path.length; i++) {
    final c = path[i];
    if (c == r'\') {
      i++;
    } else if (quote.isNotEmpty) {
      if (c == quote) quote = '';
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '[' || c == '(' && ends.lastOrNull != ']') {
      ends.add(c == '[' ? ']' : ')');
    } else if (c == ends.lastOrNull) {
      ends.removeLast();
      if (ends.isEmpty) return i;
    }
  }
  throw const FormatException('选择器括号未闭合');
}

// Each step carries its relation to the previous compound. For :has() that
// relation can also be relative to the element being tested.
typedef _CssStep = ({String relation, String base, List<(String, String)> filters});

Iterable<List<_CssStep>> _cssGroups(String path) sync* {
  var steps = <_CssStep>[];
  var relation = ' ';
  var base = StringBuffer();
  var filters = <(String, String)>[];
  for (var i = 0; i <= path.length; i++) {
    final c = i == path.length ? ',' : path[i];
    if (c == ',' || '>+~'.contains(c) || c.trim().isEmpty) {
      if (base.isNotEmpty || filters.isNotEmpty) {
        steps.add((relation: relation, base: base.toString(), filters: filters));
        base = StringBuffer();
        filters = [];
        relation = ' ';
      }
      if (c == ',') {
        if (steps.isEmpty || relation != ' ') throw const FormatException('选择器缺少元素');
        yield steps;
        steps = [];
      } else if (c.trim().isNotEmpty) {
        if (relation != ' ') throw const FormatException('选择器组合符无效');
        relation = c;
      }
    } else if (c == r'\' && i + 1 < path.length) {
      base..write(c)..write(path[++i]);
    } else if (c == '[') {
      final end = _cssEnd(path, i);
      final field = path.substring(i + 1, end);
      if (field.startsWith('^') || _attribute.hasMatch(field)) {
        filters.add(('attribute', field));
      } else {
        base.write(path.substring(i, end + 1));
      }
      i = end;
    } else if (c == ':' && _extendedCss.matchAsPrefix(path, i) != null) {
      final match = _pseudo.matchAsPrefix(path, i)!;
      final name = match[1]!.toLowerCase();
      i = match.end - 1;
      final end = match[2] == null ? i : _cssEnd(path, i);
      filters.add((name, i == end ? '' : path.substring(i + 1, end).trim()));
      i = end;
    } else {
      base.write(c);
    }
  }
}

class _JsoupSelector {
  _JsoupSelector(this.root, this.query);
  final Node root;
  final List<Element> Function(String) query;
  late final all = [if (root is Element) root as Element, ...query('*')];
  late final previous = <Element, Element>{
    for (final node in all)
      if (node.children.isNotEmpty)
        for (final pair in _siblings(node)) pair.$1: pair.$2,
  };
  int _steps = 0, _textBudget = 16 << 20;

  Iterable<(Element, Element)> _siblings(Element node) sync* {
    Element? last;
    for (final child in node.children) {
      if (last != null) yield (child, last);
      last = child;
    }
  }

  List<Element> select(String path) {
    if (path.length > 8192 || all.length > 100000) throw const FormatException('选择器或文档过大');
    final matches = _select(path, 0);
    return all.where(matches.contains).toList();
  }

  Set<Element> _select(String path, int depth, {bool relative = false}) {
    if (depth > 16) throw const FormatException('选择器嵌套过深');
    final result = <Element>{};
    for (final group in _cssGroups(path)) {
      Set<Element>? current;
      for (final step in relative ? group.reversed : group) {
        if (++_steps > 128) throw const FormatException('选择器过于复杂');
        final base = step.base;
        final nodes = base.isEmpty || base == '*' ? all.toSet() : query(base).toSet();
        // Element.select includes the element itself, querySelectorAll only descendants.
        if (root is Element && base.isNotEmpty && base != '*') {
          final sample = DocumentFragment()..append(root.clone(false));
          if (sample.querySelector(base) != null) nodes.add(root as Element);
        }
        if (relative) {
          if (current != null) nodes.retainAll(current);
        } else if (current != null || step.relation != ' ') {
          nodes.retainAll(_relatives(current ?? {if (root is Element) root as Element}, step.relation, false));
        }
        for (final (name, argument) in step.filters) {
          _filter(nodes, name, argument, depth);
        }
        current = relative ? _relatives(nodes, step.relation, true) : nodes;
      }
      result.addAll(current!);
    }
    return result;
  }

  Set<Element> _relatives(Set<Element> nodes, String relation, bool reverse) {
    final found = <Element>{};
    if (relation == ' ' && !reverse) {
      for (final e in all) {
        if (nodes.contains(e.parent) || found.contains(e.parent)) found.add(e);
      }
    } else if (relation == '>' && !reverse) {
      for (final e in nodes) {
        found.addAll(e.children);
      }
    } else if (!reverse) {
      for (final e in all) {
        final prior = previous[e];
        if (nodes.contains(prior) || relation == '~' && found.contains(prior)) found.add(e);
      }
    } else {
      Element? before(Element e) => relation == ' ' || relation == '>' ? e.parent : previous[e];
      for (final e in nodes) {
        for (var p = before(e); p != null && found.add(p); p = before(p)) {
          if (p == root || relation == '>' || relation == '+') break;
        }
      }
    }
    return found;
  }

  void _filter(Set<Element> nodes, String name, String arg, int depth) {
    if (name == 'not' || name == 'has' || name == 'is') {
      final matched = _select(arg, depth + 1, relative: name == 'has');
      if (name == 'not') {
        nodes.removeAll(matched);
      } else {
        nodes.retainAll(matched);
      }
    } else if (name == 'empty') {
      nodes.removeWhere((e) => e.nodes.any((n) => n is Element || n is Text));
    } else if (name == 'attribute') {
      if (arg.startsWith('^')) {
        final prefix = arg.substring(1).toLowerCase();
        nodes.retainWhere((e) => e.attributes.keys.any((key) => key.toString().startsWith(prefix)));
        return;
      }
      final attr = _attribute.firstMatch(arg)!;
      final key = attr[1]!.toLowerCase(), value = attr[3]!;
      if (attr[2] == '!') {
        final unquoted = value.length >= 2 && '"\''.contains(value[0]) && value.endsWith(value[0])
            ? value.substring(1, value.length - 1) : value;
        nodes.removeWhere((e) => e.attributes[key]?.toLowerCase() == unquoted.toLowerCase());
      } else {
        nodes.retainWhere((e) => e.attributes.containsKey(key));
        _regex(nodes, value, (e) => e.attributes[key]!);
      }
    } else if (name.startsWith('contains') || name.startsWith('matches')) {
      if (arg.isEmpty) throw const FormatException('选择器文本为空');
      final whole = name.contains('whole');
      final own = name.contains('own');
      String read(Element e) {
        final value = switch (name) {
          'containsdata' => e.nodes.whereType<Comment>().map((n) => n.data).join() +
              [if (e.localName == 'script' || e.localName == 'style') e, ...e.querySelectorAll('script,style')]
                  .map((node) => node.text).join(),
          _ when whole => own ? e.nodes.whereType<Text>().map((n) => n.data).join() : e.text,
          _ => own ? _ownText(e) : _text(e).replaceAll(_space, ' '),
        };
        _textBudget -= value.length;
        if (_textBudget < 0) throw const FormatException('选择器内容过长');
        return value;
      }
      if (name.startsWith('matches')) {
        _regex(nodes, arg, read);
      } else {
        final needle = arg.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
        final find = whole ? needle : needle.replaceAll(_space, ' ').toLowerCase();
        nodes.retainWhere((e) => (whole ? read(e) : read(e).toLowerCase()).contains(find));
      }
    } else {
      _positions(nodes, name, arg);
    }
  }

  void _regex(Set<Element> nodes, String pattern, String Function(Element) read) {
    final list = nodes.toList();
    final List indexes = _plan({
      'action': 'regexFilter', 'pattern': pattern, 'values': list.map(read).toList(),
    })['indexes'];
    nodes.retainAll([for (final i in indexes) list[i]]);
  }

  void _positions(Set<Element> nodes, String name, String argument) {
    final byType = name.endsWith('of-type');
    final reverse = name.contains('last');
    final index = const {'lt', 'eq', 'gt'}.contains(name);
    final arg = argument.toLowerCase().replaceAll(_space, '');
    final formula = switch (arg) {
      'odd' => '2n+1',
      'even' => '2n',
      _ when !index && !name.startsWith('nth') => '1',
      _ => arg,
    };
    final nth = index ? null : _nth.firstMatch(formula);
    final factor = switch (nth?[1]) {
      null => 0, '' || '+' => 1, '-' => -1, final value => int.parse(value),
    };
    final offset = int.parse(nth == null ? formula : nth[2] ?? '0');
    final matches = <Element>{};
    for (final parent in nodes.map((e) => e.parentNode).whereType<Node>().toSet()) {
      final children = parent.children.toList();
      final counts = <String?, int>{};
      if (name == 'only-of-type') {
        for (final e in children) {
          counts[e.localName] = (counts[e.localName] ?? 0) + 1;
        }
        matches.addAll(children.where((e) => counts[e.localName] == 1));
        continue;
      }
      for (final e in reverse ? children.reversed : children) {
        final key = byType ? e.localName : null;
        final i = counts[key] ?? 0;
        counts[key] = i + 1;
        final delta = i + 1 - offset;
        if (switch (name) {
          'eq' => i == offset,
          'gt' => i > offset,
          'lt' => i < offset,
          _ => factor == 0 ? delta == 0 : delta % factor == 0 && delta ~/ factor >= 0,
        }) {
          matches.add(e);
        }
      }
    }
    nodes.retainAll(matches);
  }
}
