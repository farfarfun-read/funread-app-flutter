import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class FontsPanel extends StatefulWidget {
  const FontsPanel({super.key});

  @override
  State<FontsPanel> createState() => _FontsState();
}

class _FontsState extends State<FontsPanel> {
  static const _channel = MethodChannel('funread/fonts');
  final _config = _channel.invokeMapMethod('config');
  Map? _rows;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') setState(() => _rows = call.arguments);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _system(Map config) async {
    final families = config['families'] as List;
    final selected = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
      title: Text(config['labels']['system']),
      children: [
        for (var i = 0; i < families.length; i++)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, i), child: Text(families[i])),
      ],
    ));
    if (selected != null && mounted) await _channel.invokeMethod('system', selected);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'];
      final rows = _rows ?? config;
      final names = rows['names'] as List;
      final text = Color(config['text']);
      final light = readerBrightness(Color(config['primary'])) == Brightness.light;
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          ReaderListBar(config: config, action: labels['default'], onAction: () => _system(config),
            trailing: PopupMenuButton<String>(
              iconColor: light ? Colors.black87 : Colors.white,
              itemBuilder: (_) => [PopupMenuItem(value: 'folder', child: Text(labels['folder']))],
              onSelected: (_) => _channel.invokeMethod('folder'),
            )),
          Expanded(child: Scrollbar(interactive: true, child: ListView.builder(
            padding: EdgeInsets.zero, itemCount: names.length,
            itemBuilder: (context, index) {
              final name = names[index] as String;
              final selected = name == rows['current'];
              final args = {'index': index, 'revision': rows['revision']};
              return Semantics(selected: selected, label: name, child: InkWell(
                onTap: () => _channel.invokeMethod('select', args),
                child: ExcludeSemantics(child: Padding(padding: const EdgeInsets.all(5), child: Row(children: [
                  Expanded(child: Padding(padding: const EdgeInsets.all(5), child: LayoutBuilder(
                    builder: (context, constraints) {
                      final ratio = MediaQuery.devicePixelRatioOf(context);
                      final width = (constraints.maxWidth * ratio).floor();
                      return FutureBuilder<Uint8List?>(
                        key: ValueKey((rows['revision'], index, width)),
                        future: _channel.invokeMethod<Uint8List>('preview', {...args, 'width': width}),
                        builder: (_, image) => image.hasData
                            ? Image.memory(image.data!, scale: ratio)
                            : Text(name, style: TextStyle(color: text, fontSize: 14)),
                      );
                    },
                  ))),
                  SizedBox.square(dimension: 24, child: selected
                      ? ImageIcon(MemoryImage(config['check']), color: text) : null),
                ]))),
              ));
            },
          ))),
        ])));
    },
  );
}
