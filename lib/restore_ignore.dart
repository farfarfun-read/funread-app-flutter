import 'package:flutter/material.dart';

class RestoreIgnorePanel extends StatefulWidget {
  const RestoreIgnorePanel({super.key, required this.items, required this.initial, required this.save});
  final List<String> items;
  final List<bool> initial;
  final Future<void> Function(int index, bool value) save;

  @override
  State<RestoreIgnorePanel> createState() => _RestoreIgnoreState();
}

class _RestoreIgnoreState extends State<RestoreIgnorePanel> {
  late final checked = List<bool>.of(widget.initial);
  final _saving = <int>{};
  String? _error;

  Future<void> _save(int index, bool value) async {
    if (!_saving.add(index)) return;
    try {
      await widget.save(index, value);
      if (mounted) {
        setState(() {
          checked[index] = value;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      _saving.remove(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).colorScheme.onSurface;
    return Material(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
            child: Text(
              '恢复忽略',
              style: TextStyle(color: text, fontSize: 20, height: 1.2, fontWeight: FontWeight.w500),
            ),
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  _error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: text),
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: widget.items.length,
              itemBuilder: (_, index) => CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                value: checked[index],
                title: Text(widget.items[index], style: TextStyle(color: text, fontSize: 18)),
                onChanged: (value) => _save(index, value!),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
