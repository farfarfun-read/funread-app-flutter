import 'package:flutter/material.dart';

class ServersPanel extends StatelessWidget {
  const ServersPanel({super.key, required this.names, required this.save, required this.open, required this.remove});
  final List<String> names;
  final Future<void> Function(String name, String url, String user, String password) save;
  final Future<void> Function(String name) open, remove;

  Future<void> _edit(BuildContext context, [String? name]) async {
    var title = name ?? '', url = '', user = '', password = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(name == null ? '添加远程书库' : '更新远程书库'),
        scrollable: true,
        content: Column(
          children: [
            TextFormField(
              initialValue: title,
              enabled: name == null,
              decoration: const InputDecoration(labelText: '名称'),
              onChanged: (text) => title = text.trim(),
            ),
            TextField(decoration: const InputDecoration(labelText: 'HTTPS 目录地址'), onChanged: (text) => url = text.trim()),
            TextField(decoration: const InputDecoration(labelText: '账号'), onChanged: (text) => user = text.trim()),
            TextField(
              decoration: const InputDecoration(labelText: '应用密码'),
              obscureText: true, autocorrect: false, enableSuggestions: false,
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
    if (title.isEmpty || title.length > 64 || (name == null && names.contains(title))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请输入不重复的书库名称，最多 64 个字符')));
      return;
    }
    await save(title, url, user, password);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        title: const Text('其他远程书库'),
        subtitle: const Text('只用于浏览和传书，不改变备份与进度同步账号。'),
        trailing: IconButton(tooltip: '添加远程书库', icon: const Icon(Icons.add), onPressed: () => _edit(context)),
      ),
      for (final name in names)
        ListTile(
          key: ValueKey(name),
          title: Text(name),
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
}
