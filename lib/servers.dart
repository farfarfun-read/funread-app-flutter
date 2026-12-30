import 'package:flutter/material.dart';

import 'app_labels.dart';

class ServersPanel extends StatelessWidget {
  const ServersPanel({super.key, required this.names, required this.save, required this.open, required this.remove,
    this.selected, this.defaultAddress, this.update, this.summary = const {}});
  final String? selected, defaultAddress;
  final Map<String, (String, String)> summary;
  final List<String> names;
  final Future<void> Function(String name, String url, String user, String password) save;
  final Future<void> Function(String previous, String name, String url, String user, String password)? update;
  final Future<void> Function(String name) open, remove;

  Future<void> _edit(BuildContext context, [String? name]) async {
    final info = summary[name];
    var title = name ?? '', url = info?.$1 ?? '', user = info?.$2 ?? '', password = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(name == null ? '添加远程书库' : '更新远程书库'),
        scrollable: true,
        content: Column(
          children: [
            TextFormField(
              initialValue: title,
              enabled: name == null || update != null,
              decoration: const InputDecoration(labelText: '名称'),
              onChanged: (text) => title = text.trim(),
            ),
            TextFormField(initialValue: url, decoration: const InputDecoration(labelText: 'HTTPS 目录地址'), onChanged: (text) => url = text.trim()),
            TextFormField(initialValue: user, decoration: const InputDecoration(labelText: '账号'), onChanged: (text) => user = text.trim()),
            TextField(
              decoration: InputDecoration(labelText: '应用密码',
                  helperText: info == null ? null : '仅修改名称时可留空'),
              obscureText: true, autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false,
              onChanged: (text) => password = text,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('验证并保存')),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
    if (title.isEmpty || title.length > 64 || title.contains(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]')) ||
        (name != title && names.contains(title))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请输入不重复的书库名称，最多 64 个字符')));
      return;
    }
    if (name != null && update != null) {
      await update!(name, title, url, user, password);
    } else {
      await save(title, url, user, password);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
    children: [
      ListTile(
        title: Text(selected == null ? '其他远程书库' : context.label('server_config', '服务器配置')),
        subtitle: const Text('只用于浏览和传书，不改变备份与进度同步账号。'),
        trailing: IconButton(tooltip: '添加远程书库', icon: const Icon(Icons.add), onPressed: () => _edit(context)),
      ),
      if (selected != null)
        ListTile(
          leading: Radio<String>(value: '', enabled: defaultAddress != null),
          title: const Text('WebDav'),
          subtitle: Text(defaultAddress ?? '请先在备份与恢复中保存 WebDav 账号'),
          onTap: defaultAddress == null ? null : () => open(''),
        ),
      for (final name in names)
        ListTile(
          key: ValueKey(name),
          leading: selected == null ? null : Radio<String>(value: name),
          title: Text(name),
          subtitle: summary[name] == null ? null : Text(summary[name]!.$1, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => open(name),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(tooltip: '编辑', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(context, name)),
              IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: Text('移除「$name」的连接配置？'),
                      content: const Text('远程文件不会被删除。'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
                        TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('移除')),
                      ],
                    ),
                  );
                  if (yes == true && context.mounted) await remove(name);
                },
              ),
            ],
          ),
        ),
    ],
    );
    if (selected == null) return content;
    return RadioGroup<String>(
      groupValue: selected,
      onChanged: (value) { if (value != null) open(value); },
      child: content,
    );
  }
}
