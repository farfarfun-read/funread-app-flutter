import 'dart:io';

class PrivateFiles {
  PrivateFiles(this.root, this.open, this.confirm);

  final Directory root;
  final Future<void> Function(File) open;
  final Future<bool> Function(String) confirm;
  final _path = <String>[];
  List<FileSystemEntity> _entries = [];
  int _revision = 0;

  static String _name(FileSystemEntity entry) => entry.path.split(Platform.pathSeparator).last;

  Future<Directory> currentDirectory(int revision) async {
    if (revision != _revision) throw StateError('目录已变化，请重新打开');
    final dir = Directory([root.path, ..._path].join(Platform.pathSeparator));
    await _check(dir);
    return dir;
  }

  Future<void> _check(FileSystemEntity entry) async {
    final base = await root.resolveSymbolicLinks();
    final target = await entry.resolveSymbolicLinks();
    if (target != entry.path || !(target == base || target.startsWith('$base${Platform.pathSeparator}'))) {
      throw const FileSystemException('目录已变化，请重新打开文件管理');
    }
  }

  Future<Map?> action(String action, Map args) async {
    if (action != 'load' && args['revision'] != _revision) throw StateError('目录已变化，请重新打开');
    final next = [..._path];
    if (action == 'path') {
      next.length = args['index'];
    } else if (action == 'open' || action == 'delete') {
      final int index = args['index'];
      if (index == 0 && next.isNotEmpty) {
        if (action != 'open') throw StateError('不能删除上级目录');
        next.removeLast();
      } else {
        final entry = _entries[index - (next.isEmpty ? 0 : 1)];
        await _check(entry);
        if (action == 'delete') {
          if (!await confirm(_name(entry))) return null;
          await _check(entry);
          await entry.delete();
        } else if (entry is File) {
          await open(entry);
          return null;
        } else {
          next.add(_name(entry));
        }
      }
    }
    final dir = Directory([root.path, ...next].join(Platform.pathSeparator));
    await _check(dir);
    if (action == 'create') {
      final name = (args['name'] as String).trim();
      if (name.isEmpty || name == '.' || name == '..' || name.contains(RegExp(r'[/\\\x00]'))) {
        throw const FormatException('无效的文件夹名');
      }
      final target = Directory('${dir.path}/$name');
      if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) {
        throw const FileSystemException('已有同名文件或目录');
      }
      await target.create();
      await _check(target);
    }
    final entries = await dir.list(followLinks: false).where((e) => e is File || e is Directory).toList();
    entries.sort((a, b) {
      if ((a is Directory) != (b is Directory)) return a is Directory ? -1 : 1;
      return _name(a).compareTo(_name(b));
    });
    _entries = entries;
    _path..clear()..addAll(next);
    return {
      'revision': ++_revision, 'path': next,
      'items': [
        if (next.isNotEmpty) {'name': '..', 'icon': 'up'},
        for (final entry in entries) {'name': _name(entry), 'icon': entry is Directory ? 'folder' : 'file'},
      ],
    };
  }
}
