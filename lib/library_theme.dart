part of 'library_home.dart';

Map<String, int> appPalette(Map settings, bool dark) {
  final colors = {
    'primary': dark ? 0xff1e2640 : 0xff2435c8,
    'accent': dark ? 0xff5e8bff : 0xff105ffa,
    'background': dark ? 0xff161b29 : 0xfff6f7fb,
    ...Map<String, int>.from(settings[dark ? 'nightPalette' : 'dayPalette'] ?? const {}),
  };
  colors['bottom'] ??= switch (colors['background']) {
    0xfff6f7fb => 0xffeceff8,
    0xff161b29 => 0xff1c2233,
    _ => colors['background']!,
  };
  return colors;
}

Map<String, dynamic> namedTheme(String name, bool dark, Map<String, int> colors) => {
  'themeName': name.trim(),
  'isNightTheme': dark,
  for (final entry in themeFields.entries)
    entry.value: '#${colors[entry.key]!.toRadixString(16).substring(2).toUpperCase()}',
};

extension _Appearance on _LibraryHomeState {
  Future<void> _paletteColor(bool dark, String key, String title) async {
    final colors = appPalette(_options, dark);
    final result = await showDialog<int>(
      context: context,
      builder: (_) => ReaderColor(config: {
        ..._colors, 'color': colors[key], 'custom': false,
        'labels': {'title': title, 'custom': '自定义', 'presets': '预设', 'ok': '确定',
          'brightness': '亮度', 'hue': '色相', 'saturation': '饱和度'},
      }),
    );
    if (!mounted || result == null) return;
    if (key == 'background' && colorLight(result) == dark) {
      _report(dark ? '夜间背景不能太亮' : '白天背景不能太暗');
      return;
    }
    await _save(dark ? 'nightPalette' : 'dayPalette', {...colors, key: result});
  }

  Future<void> _saveTheme(bool dark) async {
    final name = await inputTextDialog(context, _label('theme_name', '主题名称'), '');
    if (!mounted || name == null) return;
    final entry = namedTheme(name, dark, appPalette(_options, dark));
    final existing = <String, Map>{
      for (final row in _options['themeConfig'] ?? const []) row['themeName']: row,
    };
    if (existing.containsKey(name.trim()) && !await _confirm('替换同名主题「${name.trim()}」？')) return;
    if (!mounted) return;
    try {
      await _save('themeConfig', mergeThemes(existing, [entry]));
    } on FormatException catch (e) {
      _report(e.message);
    }
  }

  List<Widget> _paletteRows(bool dark) {
    final colors = appPalette(_options, dark);
    final mode = dark ? 'night' : 'day';
    return [
      _section(_label(mode, dark ? '夜间' : '日间')),
      for (final (key, title, summary) in [
        ('primary', 'primary', dark ? 'night_primary' : 'day_color_primary'),
        ('accent', 'accent', dark ? 'night_accent' : 'day_color_accent'),
        ('background', 'background_color', '${mode}_background_color'),
        ('bottom', 'navbar_color', '${mode}_navbar_color'),
      ])
        ListTile(
          title: Text(_label(title, title)),
          subtitle: Text(_label(summary, summary)),
          trailing: CircleAvatar(radius: 16, backgroundColor: Color(colors[key]!)),
          onTap: () => _paletteColor(dark, key, _label(summary, summary)),
        ),
      ListTile(
        title: Text(_label('background_image', '背景图片')),
        subtitle: _options['${mode}Wallpaper'] == true ? Text('虚化半径  ${_options['${mode}Blur'] ?? 0}') : null,
        onTap: () => _wallpaperOptions(mode),
      ),
      ListTile(
        title: Text(_label('save_theme_config', '保存主题配置')),
        subtitle: Text(_label('save_${mode}_theme_summary', '')),
        onTap: () => _saveTheme(dark),
      ),
    ];
  }

  File _wallpaperFile(String mode) => File('${_settings.parent.path}/wallpaper-$mode');

  Future<void> _wallpaperOptions(String mode) async {
    final key = '${mode}Wallpaper';
    final blur = '${mode}Blur';
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(_label('background_image', '背景图片')),
        children: [
          for (final item in ['背景图片虚化', '选择图片', if (_options[key] == true) '删除'])
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, item), child: Text(item)),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final file = _wallpaperFile(mode);
    try {
      if (choice == '背景图片虚化') {
        var radius = (_options[blur] as int? ?? 0).toDouble();
        final result = await showDialog<int>(
          context: context,
          builder: (dialog) => StatefulBuilder(builder: (_, change) => AlertDialog(
            title: Text(choice),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('虚化半径  ${radius.round()}'),
              Slider(value: radius, max: 25, divisions: 25, onChanged: (v) => change(() => radius = v)),
              const Text('0 为停用，启用范围 1~25'),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(dialog, radius.round()), child: const Text('确定')),
            ],
          )),
        );
        if (mounted && result != null) await _save(blur, result);
        return;
      }
      if (choice == '删除') {
        if (await file.exists()) await file.delete();
        await FileImage(file).evict();
      } else {
        final selected = await openFile(acceptedTypeGroups: [
          const XTypeGroup(label: '背景图片', extensions: ['jpg', 'jpeg', 'webp', 'png']),
        ]);
        if (selected == null || !mounted) return;
        await saveArtwork(file, selected);
      }
      if (mounted) await _save(key, choice != '删除');
    } catch (error) {
      _report(error);
    }
  }

  Widget? _wallpaper() {
    if (displayMode(_options) == '3' || _options['${_period}Wallpaper'] != true) return null;
    final radius = (_options['${_period}Blur'] as int? ?? 0).toDouble();
    return Positioned.fill(child: ColoredBox(
      color: Color(_colors['background']!),
      child: ImageFiltered(
        enabled: radius > 0,
        imageFilter: ui.ImageFilter.blur(sigmaX: radius, sigmaY: radius, tileMode: TileMode.clamp),
        child: Image.file(_wallpaperFile(_period), fit: BoxFit.cover, excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    ));
  }

  Widget _modePicker({bool toolbar = false}) {
    final current = displayMode(_options);
    final modes = [
      _label('flow_sys', '跟随系统'), _label('day', '日间'),
      _label('night_theme', '夜间'), _label('eink_theme', '电子墨水屏'),
    ];
    return PopupMenuButton<String>(
      initialValue: current,
      onSelected: (mode) {
        _options['night'] = mode == '2';
        _save('themeMode', mode);
      },
      itemBuilder: (_) => [
        for (final (index, name) in modes.indexed) PopupMenuItem(value: '$index', child: Text(name)),
      ],
      child: toolbar
          ? Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_label('theme_mode', '主题模式'), style: const TextStyle(fontSize: 14))))
          : _pill(modes[int.parse(current)]),
    );
  }

  Widget _pill(String title) => Container(
    decoration: BoxDecoration(color: Color(_colors['text']!).withValues(alpha: .12),
        borderRadius: BorderRadius.circular(18)),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    child: Text(title, style: TextStyle(fontSize: 14, color: Color(_colors['text']!))),
  );

  Widget _choice(String key, String title, String fallback, Map<String, String> items) {
    final String current = _options[key] ?? fallback;
    return PopupMenuButton<String>(
      initialValue: current,
      onSelected: (value) async {
        await _save(key, value);
        if (mounted && key == 'language') {
          await _language();
          if (mounted) _settingsRevision.value++;
        }
      },
      itemBuilder: (_) => [
        for (final entry in items.entries) PopupMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      child: ListTile(title: Text(title), trailing: _pill(items[current] ?? items[fallback]!)),
    );
  }

  Future<void> _numberSetting(bool font) async {
    final key = font ? 'fontScale' : 'barElevation';
    final fallback = font ? 0 : 4;
    final int current = _options[key] ?? fallback;
    final value = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(font ? _label('font_scale', '字体大小') : _label('bar_elevation', '导航栏阴影')),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(dialog, fallback),
              child: Text(_label('btn_default_s', '默认'))),
          for (var n = font ? 8 : 0; n <= (font ? 16 : 32); n++)
            ListTile(
              title: Text(font ? (n / 10).toStringAsFixed(1) : '$n'),
              selected: current == n,
              onTap: () => Navigator.pop(dialog, n),
            ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    await _save(key, value);
    if (font && mounted) widget.onDisplay(appLanguages[_options['language']], _labels, value);
  }

  List<Widget> _welcomeRows() => [
    SwitchListTile(
      title: Text(_label('custom_welcome', '自定义欢迎页')),
      subtitle: Text(_label('custom_welcome_summary', '是否使用自定义欢迎页')),
      value: _options['customWelcome'] ?? _background != null,
      onChanged: (value) => _save('customWelcome', value),
    ),
    for (final mode in ['day', 'night']) ...[
      _section(_label(mode, mode == 'day' ? '日间' : '夜间')),
      ListTile(
        title: Text(_label('background_image', '背景图片')),
        subtitle: Text(_label('select_image', '选择图片')),
        onTap: () => _chooseWelcome(mode, false),
        trailing: _options['${mode}WelcomeImage'] != true ? null : IconButton(tooltip: '恢复默认', onPressed: () => _chooseWelcome(mode, true),
            icon: const Icon(Icons.restore)),
      ),
      for (final (suffix, title, summary) in [
        ('Title', 'show_welcome_text', 'welcome_text'), ('Logo', 'show_icon', 'show_default_book_icon'),
      ])
        SwitchListTile(
          title: Text(_label(title, title)), subtitle: Text(_label(summary, '')),
          value: _options['$mode$suffix'] != false,
          onChanged: _options['${mode}WelcomeImage'] != true ? null : (value) => _save('$mode$suffix', value),
        ),
    ],
  ];

  Future<void> _coverRule() async {
    final Map rule = _options['coverRule'] ?? const {};
    bool enabled = rule['enable'] == true;
    String url = rule['searchUrl'] ?? '', selector = rule['coverRule'] ?? '';
    final result = await showDialog<Map>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (_, change) => AlertDialog(
        title: Text(_label('cover_rule', '封面规则')),
        scrollable: true,
        content: Column(children: [
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('启用'),
              value: enabled, onChanged: (value) => change(() => enabled = value)),
          TextFormField(initialValue: url, maxLines: null,
              decoration: InputDecoration(labelText: _label('r_search_url', '搜索地址'), hintText: 'https://…?q={{key}}'),
              onChanged: (text) => change(() => url = text.trim())),
          TextFormField(initialValue: selector, maxLines: null,
              decoration: InputDecoration(labelText: _label('rule_cover_url', '封面规则'), hintText: 'img@src'),
              onChanged: (text) => change(() => selector = text.trim())),
          const Text('启用后，进入没有封面的书籍详情时会将书名发给指定网站。'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, const {}), child: const Text('删除')),
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: url.isEmpty || selector.isEmpty ? null : () => Navigator.pop(dialog,
              {'enable': enabled, 'searchUrl': url, 'coverRule': selector}), child: const Text('确定')),
        ],
      )),
    );
    if (mounted && result != null) await _save('coverRule', result);
  }

  List<Widget> _coverRows() => [
    SwitchListTile(
      title: Text(_label('only_wifi', '仅 WiFi')),
      subtitle: Text(_label('only_wifi_summary', '仅在 WiFi 下加载网络封面')),
      value: db.coverOnlyWifi,
      onChanged: (value) => _save('loadCoverOnlyWifi', value),
    ),
    ListTile(
      title: Text(_label('cover_rule', '封面规则')),
      subtitle: Text(_label('cover_rule_summary', '进入详情页时使用封面规则重新获取封面')),
      onTap: _coverRule,
    ),
    SwitchListTile(
      title: Text(_label('use_default_cover', '总是使用默认封面')),
      subtitle: Text(_label('use_default_cover_s', '总是显示默认封面（不显示网络封面）')),
      value: _options['useDefaultCover'] == true,
      onChanged: (value) => _save('useDefaultCover', value),
    ),
    for (final (mode, suffix) in [('day', ''), ('night', 'N')]) ...[
      _section(_label(mode, mode == 'day' ? '日间' : '夜间')),
      ListTile(
        title: Text(_label('default_cover', '默认封面')),
        subtitle: Text(_label('select_image', '选择图片')),
        onTap: () => _defaultCover('${mode}Cover'),
        trailing: _options['${mode}Cover'] != true ? null : IconButton(
          tooltip: '恢复默认封面', onPressed: () => _defaultCover('${mode}Cover', reset: true),
          icon: const Icon(Icons.restore),
        ),
      ),
      for (final (field, label) in [('Name', 'cover_show_name'), ('Author', 'cover_show_author')])
        SwitchListTile(
          title: Text(_label(label, label)), subtitle: Text(_label('${label}_summary', '')),
          value: _options['coverShow$field$suffix'] != false,
          onChanged: field == 'Author' && _options['coverShowName$suffix'] == false
              ? null : (value) => _save('coverShow$field$suffix', value),
        ),
    ],
  ];
}
