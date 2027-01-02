import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_choice.dart';

const readingControlText = TextStyle(
  fontSize: 14, height: 20 / 14, letterSpacing: 0, leadingDistribution: TextLeadingDistribution.even,
);

Widget readingSlider(Map config, String title, int value, int max, ValueChanged<int> commit,
    {int? styleIndex, ValueChanged<int>? drag, int offset = 0}) {
  String format(int progress) => styleIndex == null ? '${progress + offset}' : switch (styleIndex) {
    0 => '${progress + 5}',
    1 => '${(progress - 50) / 100}',
    2 => '${(progress - 10) / 10}',
    _ => '${progress / 10}',
  };
  Widget step(String key, int by) => SizedBox.square(dimension: 44, child: IconButton(
    tooltip: config['labels'][key],
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: const EdgeInsets.all(10),
    icon: ImageIcon(config[key] == null
        ? AssetImage('assets/navigation/${by < 0 ? "reduce" : "add"}.png')
        : MemoryImage(config[key]), color: Color(config['text'])),
    onPressed: () => commit((value + by).clamp(0, max)),
  ));
  return LayoutBuilder(builder: (context, bounds) {
    // Keep both 44 dp buttons and a usable track when a split window is
    // narrower than the two 60 dp labels in view_detail_seek_bar.
    final labelWidth = ((bounds.maxWidth - 2 * 44 - 28) / 2).clamp(0.0, 60.0);
    return Row(children: [
      SizedBox(width: labelWidth, child: Tooltip(message: title, child: Text(
        title, style: readingControlText, maxLines: 1, overflow: TextOverflow.ellipsis,
      ))),
      step('minus', -1),
      Expanded(child: SizedBox(height: 28, child: Slider(
        activeColor: Color(config['accent']),
        max: max.toDouble(), divisions: max, value: value.toDouble(),
        padding: EdgeInsets.symmetric(horizontal: labelWidth < 60 ? 6 : 16),
        semanticFormatterCallback: (value) => '$title ${format(value.round())}',
        onChanged: (value) => (drag ?? commit)(value.round()),
        onChangeEnd: drag == null ? null : (value) => commit(value.round()),
      ))),
      step('plus', 1),
      SizedBox(width: labelWidth, child: FittedBox(
        alignment: Alignment.centerRight, fit: BoxFit.scaleDown, child: Text(format(value), style: readingControlText),
      )),
    ]);
  });
}


class ReadStyleControls extends StatefulWidget {
  const ReadStyleControls({
    super.key,
    required this.config,
    required this.sliders,
    required this.preview,
    required this.onAction,
  });

  final Map config;
  final List<Widget> sliders;
  final Future<Uint8List?> Function(int) preview;
  final Future<void> Function(String, Object?) onAction;

  @override
  State<ReadStyleControls> createState() => _ReadStyleControlsState();
}

class _ReadStyleControlsState extends State<ReadStyleControls> {
  final _images = <int, Future<Uint8List?>>{};
  Map get config => widget.config;
  Map get labels => config['labels'];
  Color get text => Color(config['text']);
  Color get accent => Color(config['accent']);

  Future<void> _open(String key) async {
    final List? options = config['options'][key];
    if (options == null) return widget.onAction(key, null);
    final selected = await readerChoice(context, labels[key], options, colors: config);
    if (mounted && selected != null) await widget.onAction(key, selected);
  }

  Widget _button(String key) {
    final String title = switch (key) {
      'weight' => labels['weightText'],
      'converter' => '简/繁',
      _ => labels[key],
    };
    final active = switch (key) {
      'weight' => (config['weight'] as int) * 2,
      'converter' => ((config['converter'] as int) - 1) * 2,
      _ => -1,
    };
    final directFont = key == 'font' && config['options'][key] == null;
    return Semantics(
      button: true,
      label: labels[key],
      excludeSemantics: true,
      onTap: () => _open(key),
      onLongPress: directFont ? () => widget.onAction(key, 3) : null,
      child: InkWell(
        onTap: () => _open(key),
        onLongPress: directFont ? () => widget.onAction(key, 3) : null,
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: text),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                for (var i = 0; i < title.length; i++)
                  TextSpan(
                    text: title[i],
                    style: i == active ? TextStyle(color: accent) : null,
                  ),
              ],
            ),
            style: const TextStyle(fontSize: 13, letterSpacing: 0),
          ),
        ),
      ),
    );
  }

  Widget _animation(int index, String label, int width) {
    final active = config['animation'] == index;
    return Expanded(
      flex: width,
      child: Semantics(
        selected: active,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          onTap: () {
            if (!active) widget.onAction('animation', index);
          },
          child: Container(
            alignment: Alignment.center,
            margin: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minHeight: 32),
            padding: const EdgeInsets.fromLTRB(1, 2, 1, 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: active ? accent : null,
              border: Border.all(color: active ? accent : text, width: 2),
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(
              label, maxLines: 1, textAlign: TextAlign.center,
              style: TextStyle(color: active ? Colors.white : text, fontSize: 14, height: 22 / 14, letterSpacing: 0),
            )),
          ),
        ),
      ),
    );
  }

  Widget _preview(BuildContext context, int i) {
    final List styles = config['styles'];
    final add = i == styles.length;
    final active = !add && config['selected'] == i;
    final color = add ? text : Color(styles[i]['color']);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(
        button: true,
        selected: active,
        child: ClipOval(
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => widget.onAction(add ? 'add' : 'select', add ? null : i),
            onLongPress: add ? null : () => widget.onAction('edit', i),
            child: Container(
              width: 48,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: add || styles[i]['background'] == null ? null : Color(styles[i]['background']),
              ),
              foregroundDecoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: active ? accent : color),
              ),
              child: add
                  ? Icon(Icons.add, semanticLabel: labels['add'], color: color, size: 32)
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        FutureBuilder<Uint8List?>(
                          future: _images.putIfAbsent(i, () => widget.preview(i)),
                          builder: (_, image) => image.hasData
                              ? Image.memory(image.data!, fit: BoxFit.cover, cacheWidth: 100, cacheHeight: 150)
                              : const SizedBox.shrink(),
                        ),
                        // CircleImageView centers the complete name before clipping the circle.
                        OverflowBox(
                          minWidth: 0,
                          maxWidth: double.infinity,
                          minHeight: 0,
                          maxHeight: double.infinity,
                          child: Text(
                            styles[i]['name'],
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: color,
                              fontSize: 15,
                              letterSpacing: 0,
                              fontWeight: active ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rule = Divider(height: 17, indent: 16, endIndent: 16, color: Color(config['divider']));
    final List animations = config['animations'];
    final caption = TextStyle(color: text.withValues(alpha: text.a * .75), fontSize: 12, height: 1.5, letterSpacing: 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: LayoutBuilder(
            builder: (context, bounds) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: bounds.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final key in ['weight', 'font', 'indent', 'converter', 'padding', 'tips']) _button(key),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: widget.sliders),
        ),
        rule,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(labels['animation'], style: caption),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: LayoutBuilder(builder: (context, bounds) {
            // LinearLayout distributes leftover pixels to the trailing buttons.
            final count = animations.length;
            final pixels = (bounds.maxWidth * MediaQuery.devicePixelRatioOf(context)).round();
            if (count == 0) return const SizedBox.shrink();
            final width = pixels < count ? 1 : pixels ~/ count;
            final extra = count - pixels % count;
            return Row(children: [
              for (var i = 0; i < count; i++) _animation(i, animations[i], i < extra ? width : width + 1),
            ]);
          }),
        ),
        rule,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 10, 12),
          child: Row(
            children: [
              Expanded(child: Text(labels['styles'], style: caption)),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                child: Text(labels['share'], style: TextStyle(color: text, fontSize: 14, letterSpacing: 0)),
              ),
              const SizedBox(width: 4),
              SizedBox.square(
                dimension: 32,
                child: Transform.scale(
                  scale: 22 / 18,
                  child: Checkbox(
                    value: config['share'],
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const CircleBorder(),
                    checkColor: accent,
                    fillColor: WidgetStatePropertyAll(Color(config['checkFill'])),
                    side: BorderSide(color: Color(config['checkEdge']), width: 2.5),
                    semanticLabel: labels['share'],
                    onChanged: (value) => widget.onAction('share', value),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemExtent: 60,
            itemCount: (config['styles'] as List).length + 1,
            itemBuilder: _preview,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
