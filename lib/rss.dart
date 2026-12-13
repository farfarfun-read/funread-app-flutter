import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/rss');
const _drawables = 'android/app/src/main/res/drawable';

class RssScreen extends StatefulWidget {
  const RssScreen({super.key});

  @override
  State<RssScreen> createState() => _RssScreenState();
}

class _RssScreenState extends State<RssScreen> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  Map<dynamic, dynamic>? _config;
  List<String> _groups = [];
  List<Map> _items = [];
  bool _failed = false;

  Color color(String key) => Color(_config![key] as int);
  String label(String key) => _config!['labels'][key] as String;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'blur') _focus.unfocus();
      if (call.method == 'update') {
        setState(() {
          _groups = List<String>.from(call.arguments['groups']);
          _items = List<Map>.from(call.arguments['items']);
        });
      }
    });
    _configure();
  }

  Future<void> _configure() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (mounted) setState(() => _config = config);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _invoke(String method, [String? key]) async {
    try {
      await _channel.invokeMethod<void>(method, key);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? error.code)),
        );
      }
    }
  }

  void _search(String text) {
    _query.value = TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length),
    );
    _invoke('query', text);
  }

  Future<void> _menu(BuildContext tile, Map item) async {
    final box = tile.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(Offset(box.size.width / 2 - 25, 66), ancestor: overlay);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(anchor & Size.zero, Offset.zero & overlay.size),
      items: [
        for (final key in ['top', 'edit', 'disable', 'delete'])
          PopupMenuItem(value: key, child: Text(label(key))),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(label('prompt')),
          content: Text('${label('confirm')}\n${item['name']}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _invoke(action, item['key']);
  }

  Widget _toolbar(Color foreground) => Row(children: [
    const SizedBox(width: 16),
    Expanded(child: Container(
      height: 30,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(35),
        color: const Color(0x10000000),
        border: Border.all(color: const Color(0x10000000), width: 0.5),
      ),
      child: TextField(
        controller: _query,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        onChanged: (value) => _invoke('query', value),
        onSubmitted: (_) => _focus.unfocus(),
        style: TextStyle(fontSize: 16, color: foreground),
        decoration: InputDecoration(
          hintText: label('title'), hintStyle: TextStyle(color: foreground),
          prefixIcon: Icon(Icons.search, color: foreground, size: 18),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          suffixIconConstraints: const BoxConstraints(maxHeight: 30, maxWidth: 36),
          suffixIcon: ValueListenableBuilder(
            valueListenable: _query,
            builder: (_, value, _) => value.text.isEmpty ? const SizedBox.shrink() : IconButton(
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              padding: EdgeInsets.zero, icon: Icon(Icons.close, size: 18, color: foreground),
              onPressed: () => _search(''),
            ),
          ),
          isDense: true, border: InputBorder.none, contentPadding: const EdgeInsets.only(top: 4),
        ),
      ),
    )),
    IconButton(tooltip: label('favorites'), icon: const Icon(Icons.star),
      onPressed: () => _invoke('favorites')),
    PopupMenuButton<String>(
      tooltip: label('group'), icon: const Icon(Icons.groups),
      onSelected: (value) {
        _search('group:$value');
        _focus.unfocus();
      },
      itemBuilder: (_) => [
        for (final group in _groups) PopupMenuItem(value: group, child: Text(group)),
      ],
    ),
    IconButton(tooltip: label('settings'), icon: const Icon(Icons.settings),
      onPressed: () => _invoke('settings')),
  ]);

  @override
  Widget build(BuildContext context) {
    if (_config == null) {
      return Center(child: _failed
          ? IconButton(onPressed: _configure, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator());
    }
    final background = color('background');
    final primary = color('primary');
    final foreground = ThemeData.estimateBrightnessForColor(primary) == Brightness.dark
        ? Colors.white : Colors.black87;
    return Theme(
      data: ThemeData(brightness: ThemeData.estimateBrightnessForColor(background), useMaterial3: false),
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 0, toolbarHeight: 50,
          backgroundColor: primary, foregroundColor: foreground,
          title: _toolbar(foreground),
        ),
        body: GridView.builder(
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4, mainAxisExtent: 98 + MediaQuery.textScalerOf(context).scale(36),
          ),
          itemCount: _items.length + 1,
          itemBuilder: (_, index) => Builder(builder: (tile) {
            final item = index == 0 ? null : _items[index - 1];
            return InkWell(
              onTap: () => item == null ? _invoke('rules') : _invoke('open', item['key']),
              onLongPress: item == null ? null : () => _menu(tile, item),
              child: Column(children: [
                const SizedBox(height: 16),
                ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox.square(
                  dimension: 50,
                  child: item == null
                      ? Image.asset('$_drawables/image_funread.png', fit: BoxFit.cover, excludeFromSemantics: true)
                      : _Icon(key: ValueKey((item['key'], item['icon'])), item: item),
                )),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(item?['name'] ?? label('rules'), textAlign: TextAlign.center,
                    style: TextStyle(color: color('secondary'), fontSize: 13),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ]),
            );
          }),
        ),
      ),
    );
  }
}

class _Icon extends StatefulWidget {
  const _Icon({super.key, required this.item});
  final Map item;

  @override
  State<_Icon> createState() => _IconState();
}

class _IconState extends State<_Icon> {
  late final _image = widget.item['icon'] == null ? null
      : _channel.invokeMethod<Uint8List>('icon', widget.item['key']);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _image,
    builder: (_, snapshot) {
      final data = snapshot.data;
      if (data == null) {
        return Image.asset('$_drawables/image_rss.jpg', fit: BoxFit.cover, excludeFromSemantics: true);
      }
      return Image.memory(data, fit: BoxFit.cover, excludeFromSemantics: true);
    },
  );
}
