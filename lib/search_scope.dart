import 'package:flutter/material.dart';

import 'api.dart';
import 'reader_theme.dart';

Iterable<String> sourceGroups(Map source) => (source['bookSourceGroup'] as String? ?? '')
    .split(RegExp('[,;，；]'))
    .map((item) => item.trim())
    .where((item) => item.isNotEmpty);

List<String> orderedSourceGroups(Iterable<Map> sources) {
  final names = sources.expand(sourceGroups).toSet().toList();
  if (names.length < 2) return names;
  final order = sourceManagementOrder(1, true, List.filled(names.length, 0), names);
  return [for (final i in order.first) names[i]];
}

class SearchScope {
  const SearchScope({this.url, this.groups = const []});
  final String? url;
  final List<String> groups;

  factory SearchScope.saved(Map settings) => switch (settings['searchScope']) {
    final String url when url.isNotEmpty => SearchScope(url: url),
    final List groups => SearchScope(groups: groups.whereType<String>().toList()),
    _ => const SearchScope(),
  };

  // SearchScope.save shares a single selected group with the source picker.
  Map save(Map settings) => {...settings, 'searchScope': url ?? groups,
    'group': url == null && groups.length == 1 ? groups.single : ''};

  SearchScope available(Iterable<Map> sources) {
    if (url != null) return sources.any(accepts) ? this : const SearchScope();
    if (groups.isEmpty) return this;
    final enabled = sources.where(const SearchScope().accepts).expand(sourceGroups).toSet();
    final valid = groups.where(enabled.contains).toList();
    return valid.length == groups.length ? this : SearchScope(groups: valid);
  }

  bool accepts(Map source) {
    if (source['enabled'] != 1 || (source['searchUrl'] ?? '').trim().isEmpty) return false;
    if (url != null) return source['bookSourceUrl'] == url;
    return groups.isEmpty || sourceGroups(source).any(groups.contains);
  }
}

class SearchScopePanel extends StatefulWidget {
  const SearchScopePanel({super.key, required this.sources, required this.scope, required this.finish});
  final List<Map> sources;
  final SearchScope scope;
  final ValueChanged<SearchScope?> finish;

  @override
  State<SearchScopePanel> createState() => _ScopeState();
}

class _ScopeState extends State<SearchScopePanel> {
  late final _selected = widget.scope.groups.toSet();
  late final List<String> _groups = orderedSourceGroups(widget.sources);
  late String? _source = widget.scope.url;
  late bool _single = _source != null;
  final _filter = TextEditingController();
  bool _searching = false;
  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _finish(String key) {
    if (key == 'cancel') {
      widget.finish(null);
    } else if (key == 'all') {
      widget.finish(const SearchScope());
    } else if (_single) {
      if (_source != null) widget.finish(SearchScope(url: _source));
    } else {
      widget.finish(SearchScope(groups: _selected.toList()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    final accent = theme.primary, text = theme.onSurface;
    final query = _filter.text.trim().toLowerCase();
    final sources = [
      for (final row in widget.sources)
        if ([
          row['bookSourceName'],
          row['bookSourceUrl'],
          row['bookSourceGroup'] ?? '',
        ].join(' ').toLowerCase().contains(query))
          row,
    ];
    String label(String key) => const {
      'group': '分组',
      'source': '书源',
      'filter': '筛选',
      'title': '搜索范围',
      'ok': '确认',
      'cancel': '取消',
      'all': '全部书源',
    }[key]!;
    Widget mode(bool single) {
      final active = single == _single;
      final foreground = readerBrightness(accent) == Brightness.dark ? Colors.white : Colors.black;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: InkWell(
            onTap: () {
              if (active) return;
              setState(() => _single = single);
            },
            child: Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.all(4),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: active ? accent : null,
                border: Border.all(width: 2, color: active ? accent : text),
              ),
              child: Text(
                label(single ? 'source' : 'group'),
                maxLines: 1,
                style: TextStyle(color: active ? foreground : text, fontSize: 14),
              ),
            ),
          ),
        ),
      );
    }

    Widget action(String key) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 16),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => _finish(key),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(label(key), style: TextStyle(color: key == 'cancel' ? theme.onSurfaceVariant : accent)),
          ),
        ),
      ),
    );
    final list = Scrollbar(
      child: ListView.builder(
        key: ValueKey(_single),
        padding: EdgeInsets.zero,
        itemCount: _single ? sources.length : _groups.length,
        itemBuilder: (_, i) {
          final String title = _single ? sources[i]['bookSourceName'] : _groups[i];
          final checked = _selected.contains(title);
          void choose() => setState(() {
            if (_single) {
              _source = sources[i]['bookSourceUrl'];
            } else if (checked) {
              _selected.remove(title);
            } else {
              _selected.add(title);
            }
          });
          return MergeSemantics(
            child: InkWell(
              onTap: choose,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 32,
                      child: _single
                          ? Radio<String>(value: sources[i]['bookSourceUrl'], activeColor: accent)
                          : Checkbox(value: checked, activeColor: accent, onChanged: (_) => choose()),
                    ),
                    Expanded(
                      child: Text(title, style: TextStyle(color: text)),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    return Material(
      child: Column(
        children: [
          AppBar(
            primary: false,
            automaticallyImplyLeading: false,
            title: _single && _searching
                ? TextField(
                    controller: _filter,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: theme.onPrimary),
                    decoration: InputDecoration(
                      hintText: label('filter'),
                      hintStyle: TextStyle(color: theme.onPrimary),
                    ),
                  )
                : Text(label('title')),
            actions: [
              if (_single)
                IconButton(
                  tooltip: label('filter'),
                  icon: Icon(_searching ? Icons.close : Icons.search),
                  onPressed: () {
                    if (_filter.text.isNotEmpty) {
                      setState(_filter.clear);
                    } else {
                      setState(() => _searching = !_searching);
                    }
                  },
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(children: [mode(false), mode(true)]),
          ),
          Expanded(
            child: RadioGroup<String>(
              groupValue: _source,
              onChanged: (url) {
                if (url != null) setState(() => _source = url);
              },
              child: list,
            ),
          ),
          Row(
            children: [const SizedBox(width: 10), action('all'), const Spacer(), action('cancel'), action('ok')],
          ),
        ],
      ),
    );
  }
}
