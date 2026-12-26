import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'reader_cover.dart';

const _channel = MethodChannel('funread/info');

class BookInfoScreen extends StatefulWidget {
  const BookInfoScreen({super.key});

  @override
  State<BookInfoScreen> createState() => _BookInfoScreenState();
}

class _BookInfoScreenState extends State<BookInfoScreen> {
  late Map _config;
  Map? _data;
  Uint8List? _cover;
  bool _failed = false;

  Map get book => _data!;
  String label(String key) => _config['labels'][key];
  Color color(String key) => Color(_config[key]);

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'update') {
        final data = call.arguments as Map;
        setState(() {
          if (_data?['cover'] != data['cover'] || _data?['origin'] != data['origin']) _cover = null;
          _data = data;
        });
      }
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      _config['artwork'] = await coverSettings(context, _channel);
      if (!mounted) return;
      final data = await _channel.invokeMapMethod('ready');
      if (mounted) setState(() => _data = data);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _action(String method, [int? item]) async {
    try {
      await _channel.invokeMethod(method, item);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
      }
    }
  }

  Future<void> _menu(BuildContext anchor, Set<int> pinned) async {
    try {
      final items = await _channel.invokeListMethod<Map>('menu');
      if (!anchor.mounted || items == null) return;
      final selected = await readerActionMenu(anchor, items.where((item) => !pinned.contains(item['id'])));
      if (mounted && selected != null) await _action('item', selected);
    } on PlatformException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
    }
  }

  AppBar _toolbar() {
    final edit = book['shelf'] == true;
    final pins = [if (edit) 'edit', if (!edit || MediaQuery.sizeOf(context).width >= 360) 'share'];
    return AppBar(
      backgroundColor: Colors.transparent, elevation: 0, foregroundColor: Colors.white,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      iconTheme: const IconThemeData(color: Colors.white70),
      leading: BackButton(onPressed: () => _action('back')),
      title: Text(label('title'), maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        for (final key in pins) IconButton(
          tooltip: label(key), onPressed: () => _action('item', _config[key]),
          icon: _config['icons'][key] == null ? Icon(key == 'edit' ? Icons.edit : Icons.share)
              : ImageIcon(MemoryImage(_config['icons'][key])),
        ),
        Builder(builder: (anchor) => IconButton(
          tooltip: label('overflow'), icon: const Icon(Icons.more_vert),
          onPressed: () => _menu(anchor, {for (final key in pins) _config[key] as int}),
        )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return Material(color: Colors.transparent, child: Center(child: _failed
          ? IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator()));
    }
    final landscape = _config['landscape'] == true;
    final background = color('background');
    final content = <Widget>[
      if (!landscape) _row('author', 'by'),
      _row('origin', 'from', 'source'),
      _row('latest', 'latest'),
      _row('group', 'group', 'group'),
      if (landscape || book['webFile'] != true) _row('toc', 'toc', 'toc'),
      const SizedBox(height: 16),
      SelectableText(book['intro'], style: TextStyle(color: color('secondary'), fontSize: 14, height: 1.45)),
      const SizedBox(height: 20),
    ];
    return Theme(
      data: ThemeData(brightness: readerBrightness(background), useMaterial3: false),
      child: Stack(fit: StackFit.expand, children: [
        if (_config['ink'] != true) _background(),
        const ColoredBox(color: Color(0x50000000)),
        Scaffold(
          appBar: _toolbar(),
          backgroundColor: Colors.transparent,
          body: SafeArea(top: false, bottom: false, child: Row(children: [
            if (landscape) Expanded(child: ListView(padding: EdgeInsets.zero, children: [_header(true)])),
            Expanded(child: Column(children: [
              Expanded(child: landscape
                  ? Material(color: background, child: ListView(
                      padding: const EdgeInsets.all(16), children: content))
                  : RefreshIndicator(
                      color: color('accent'),
                      onRefresh: () => _action('refresh'),
                      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                        SliverToBoxAdapter(child: _header(false)),
                        SliverFillRemaining(hasScrollBody: false, child: Material(
                          color: background,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: content),
                          ),
                        )),
                      ]),
                    )),
              _actions(),
            ])),
          ])),
        ),
      ]),
    );
  }

  Widget _background() {
    final bytes = _cover ?? (_config['artwork']['image'] as Uint8List);
    final sigma = 10.6 / MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      label: _config['backgroundLabel'], image: true,
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [
            ...previous, ?current,
          ]),
          child: Image.memory(bytes, key: ObjectKey(bytes), fit: BoxFit.cover, excludeFromSemantics: true),
        ),
      ),
    );
  }

  Widget _header(bool landscape) {
    final background = color('background');
    final kinds = book['kinds'] as List;
    return Column(children: [
      SizedBox(height: landscape ? 30 : 8),
      SizedBox(
        width: double.infinity, height: landscape ? 206 : 168,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned.fill(top: landscape ? 128 : 90, child: ClipPath(
            clipper: const _Arc(), clipBehavior: Clip.antiAlias, child: ColoredBox(color: background))),
          Card(
            margin: const EdgeInsets.all(3), elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(landscape ? 5 : 8)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _action('cover'), onLongPress: () => _action('photo'),
              child: Semantics(label: label('cover'), image: true, child: SizedBox(
                width: landscape ? 130 : 110, height: landscape ? 182 : 154,
                child: ReaderCover(
                  key: ValueKey((book['name'], book['author'], book['cover'], book['origin'])),
                  channel: _channel, settings: _config['artwork'], accent: color('accent'),
                  path: book['cover'], name: book['name'], author: book['author'],
                  onImage: _config['ink'] == true ? null : (data) => setState(() => _cover = data),
                ),
              )),
            ),
          ),
        ]),
      ),
      Material(color: background, child: Padding(
        padding: EdgeInsets.fromLTRB(landscape ? 10 : 24, 10, landscape ? 16 : 24, 7),
        child: Column(children: [
          InkWell(
            onTap: () => _action('name'),
            child: SizedBox(width: double.infinity, child: Text(book['name'],
              textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, maxLines: 2,
              style: TextStyle(color: color('text'), fontSize: 20, fontWeight: FontWeight.bold))),
          ),
          const SizedBox(height: 8),
          if (kinds.isNotEmpty) SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 6, children: [
              for (final kind in kinds) Container(
                decoration: BoxDecoration(
                  color: color('accent').withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(kind, style: TextStyle(fontSize: 12, color: color('accent'))),
              ),
            ]),
          ),
          if (!landscape) const SizedBox(height: 6),
          if (landscape) _row('author', 'by'),
        ]),
      )),
    ]);
  }

  Widget _row(String icon, String key, [String? action]) {
    final bytes = _config['icons'][icon];
    final text = Text(book[key], maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, color: color(icon == 'author' ? 'secondary' : 'summary')));
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          if (bytes != null) ImageIcon(MemoryImage(bytes), size: 16, color: color('summary')),
          const SizedBox(width: 6),
          Expanded(child: icon == 'author' || icon == 'origin'
              ? InkWell(onTap: () => _action(icon), child: text) : text),
          if (action != null) ...[
            const SizedBox(width: 14),
            _button(action, label(action), false),
          ],
        ]),
      ),
    );
  }

  Widget _button(String method, String title, bool large) {
    final shelf = method == 'shelf';
    final bg = color(shelf ? 'bottom' : 'accent');
    final dark = readerBrightness(bg) == Brightness.dark;
    return Material(
      borderRadius: BorderRadius.circular(large ? 23 : 8),
      color: shelf ? const Color(0x10000000) : bg,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: () => _action(method), child: Container(
        constraints: BoxConstraints(minHeight: large ? 46 : 32),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        alignment: large ? Alignment.center : null,
        child: Center(widthFactor: 1, child: Text(title, textAlign: TextAlign.center,
          style: TextStyle(color: dark ? Colors.white : Colors.black87, fontSize: large ? 15 : 12,
              fontWeight: large ? FontWeight.bold : FontWeight.normal))),
      )),
    );
  }

  Widget _actions() => ColoredBox(color: color('bottom'), child: SafeArea(top: false, child: Column(
    mainAxisSize: MainAxisSize.min, children: [
      ReaderDivider(color: Color(_config['divider'] ?? 0x8fe0e0e0)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(children: [
        Expanded(child: _button('shelf', label(book['shelf'] ? 'remove' : 'add'), true)),
        const SizedBox(width: 10),
        Expanded(child: _button('read', label('read'), true)),
      ])),
    ],
  )));
}

class _Arc extends CustomClipper<Path> {
  const _Arc();
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 36)
    ..quadraticBezierTo(size.width / 2, 0, size.width, 36)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_Arc oldClipper) => false;
}
