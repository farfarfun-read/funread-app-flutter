import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/file_manager.dart';
import 'package:funread_app_flutter/reader_theme.dart' show ReaderSearchHint;

void main() {
  testWidgets('筛选提示图标跟随字号，半像素起点保持图标边角透明', (tester) async {
    const key = Key('hint');
    for (final scale in [1.0, 1.3]) {
      await tester.pumpWidget(MaterialApp(home: Center(child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: const RepaintBoundary(key: key, child: SizedBox(width: 160, height: 30,
          child: Padding(padding: EdgeInsets.only(left: .5),
            child: ReaderSearchHint(label: '筛选', foreground: Colors.white)))),
      ))));
      await tester.pumpAndSettle();
      final bounds = tester.getRect(find.byKey(key));
      expect(tester.getTopLeft(find.text('筛选')).dx - bounds.left, closeTo(6.5 + 14 * scale, .01));
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      await tester.runAsync(() async {
        for (final ratio in [1.0, 2.0]) {
          final image = await boundary.toImage(pixelRatio: ratio);
          try {
            final bytes = (await image.toByteData())!;
            int alpha(double x, double y) {
              final px = ((3.5 + x * scale) * ratio).floor();
              final py = ((16 + (y - 7) * scale) * ratio).floor();
              return bytes.getUint8((py * image.width + px) * 4 + 3);
            }
            expect(alpha(12.9, .8), 0);
            expect(alpha(1, 13.4), 0);
            expect(alpha(6, 6), 0);
            expect(alpha(6.3, .5), greaterThan(40));
            expect(alpha(11.5, 11.4), greaterThan(40));
          } finally {
            image.dispose();
          }
        }
      });
    }
  });

  testWidgets('文件管理路径栏使用日夜卡片色，工具栏阴影不压在路径上', (tester) async {
    for (final (background, card) in [(0xfff6f7fb, 0xffffffff), (0xff121621, 0xff1c2233)]) {
      await tester.pumpWidget(MaterialApp(home: FileManagerScreen(
        key: ValueKey(background),
        config: {
          'hint': '筛选', 'labels': {'clear': '清空'}, 'primary': 0xff2435c8,
          'background': background, 'card': background, 'text': 0xff212121,
        },
        action: (_, _) async => {'path': [], 'items': [], 'revision': 1},
      )));
      await tester.pumpAndSettle();
      expect(tester.widget<AppBar>(find.byType(AppBar)).elevation, 0);
      expect(tester.widget<BackButton>(find.byType(BackButton)).color, Colors.white.withValues(alpha: .7));
      final path = find.ancestor(of: find.text('root'), matching: find.byType(Material)).first;
      expect(tester.widget<Material>(path).color, Color(card));
      expect(tester.getSize(path).height, 24);
    }
  });

  test('自带和手动导出保留同名文件并拒绝越界路径、链接及失效目录', () async {
    final root = await Directory.systemTemp.createTemp('funread-folder-');
    addTearDown(() => root.delete(recursive: true));
    final dir = await Directory('${await root.resolveSymbolicLinks()}/书籍').create();
    final link = await Link('${root.path}/link').create(dir.path);
    final bytes = Uint8List.fromList([1, 2, 3]);
    const name = '清晨渡口.zip';
    await writeNewFile(dir, name, bytes);
    final rejected = throwsA(isA<FileSystemException>());
    for (final invalid in [name, '../outside', r'..\outside', 'a\u0000b', '', '.', '..']) {
      await expectLater(writeNewFile(dir, invalid, Uint8List(0)), rejected);
    }
    await expectLater(writeNewFile(Directory(link.path), '新文件', bytes), rejected);
    await expectLater(writeNewFile(Directory('${dir.path}/missing'), '新文件', bytes), rejected);
    expect(await File('${dir.path}/$name').readAsBytes(), bytes);
    expect(await dir.list().length, 1);
  });

  testWidgets('manual input keeps spaces and cancel does not submit a directory', (tester) async {
    final calls = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 304,
            height: 150,
            child: FileActionsPanel(
              config: const {
                'title': '手动输入',
                'manual': true,
                'items': [],
                'labels': {'hint': '路径', 'ok': '确定', 'cancel': '取消'},
                'accent': 0xff0000ff,
                'card': 0xffffffff,
                'primary': 0xff000000,
                'background': 0xffffffff,
                'text': 0xff000000,
              },
              onResult: calls.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(TextField)).width, 264);
    const path = '/storage/emulated/0/书 目录 ';
    await tester.enterText(find.byType(TextField), path);
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(calls.single, path);
    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(calls.last, isNull);
  });

  testWidgets('file action titles keep their original indices even when duplicated', (tester) async {
    final selected = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 320,
              height: 206,
              child: FileActionsPanel(
                config: const {
                  'title': '选择文件',
                  'items': ['系统', '应用', '系统'],
                  'accent': 0xff0000ff,
                  'card': 0xffffffff,
                  'primary': 0xff000000,
                  'background': 0xffffffff,
                  'text': 0xff000000,
                },
                onResult: selected.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('系统'), findsNWidgets(2));
    final top = tester.getTopLeft(find.byType(FileActionsPanel)).dy;
    expect(tester.getCenter(find.text('选择文件')).dy - top, 33.5);
    expect(tester.getCenter(find.text('系统').first).dy - top, 79);
    await tester.tap(find.text('系统').last);
    await tester.pump();
    expect(selected, [2]);
  });

  testWidgets('picker skips disabled files and forgets the selection on navigation', (tester) async {
    final updates = StreamController<Map>.broadcast();
    addTearDown(updates.close);
    final calls = <MethodCall>[];
    await tester.pumpWidget(
      MaterialApp(
        home: FileManagerScreen(
          picker: true,
          updates: updates.stream,
          config: const {
            'title': '选择文件',
            'labels': {'create': '新建', 'ok': '确定', 'cancel': '取消'},
            'card': 0xffffffff,
            'primary': 0xff000000,
            'background': 0xffffffff,
            'text': 0xff000000,
            'secondary': 0xa6000000,
            'disabled': 0xff888888,
            'accent': 0xff4455ff,
          },
          action: (name, data) async {
            calls.add(MethodCall(name, data));
            return null;
          },
        ),
      ),
    );
    await tester.pump();
    Future<void> send(int revision) async {
      updates.add({
        'revision': revision,
        'path': [],
        'items': [
          {'icon': 'folder', 'name': '目录'},
          {'icon': 'file', 'name': 'book.txt', 'enabled': true},
          {'icon': 'file', 'name': 'book.zip', 'enabled': false},
        ],
      });
      await tester.pumpAndSettle();
    }

    await send(1);
    await tester.tap(find.text('book.txt'));
    await tester.pumpAndSettle();
    final label = find.text('book.txt');
    expect(tester.widget<Text>(label).style!.color, Colors.black);
    final row = find.ancestor(of: label, matching: find.byType(DecoratedBox)).first;
    expect(tester.getSize(row).height, 34);
    final border = tester.widget<DecoratedBox>(row).decoration as BoxDecoration;
    expect(border.color, isNull);
    expect(border.border, Border.all(color: const Color(0xa6000000)));
    await tester.tap(find.text('book.zip'));
    expect(tester.getSemantics(find.text('确定')).rect.height, lessThan(60));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'confirm');
    expect(calls.last.arguments, {'revision': 1, 'index': 1});
    await tester.tap(find.text('目录'));
    await tester.pump();
    expect(calls.last.method, 'open');
    await send(2);
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(calls.last.arguments, {'revision': 2, 'index': null});
    await tester.tap(find.byTooltip('新建'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '子目录');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('确定')));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'create');
    expect(calls.last.arguments['name'], '子目录');
  });

  testWidgets('filter retains original row identity across open, delete and path navigation', (tester) async {
    final calls = <MethodCall>[];
    Future<Map?> action(String name, Map data) async {
      final call = MethodCall(name, data);
      calls.add(call);
      if (call.method == 'open') return null;
      return {
        'revision': calls.length,
        'path': ['文件夹'],
        'items': [
          {'icon': 'up', 'name': '文件夹'},
          {'icon': 'folder', 'name': '目录'},
          {'icon': 'file', 'name': '10.txt'},
          if (call.method != 'delete') {'icon': 'file', 'name': '2.txt'},
        ],
      };
    }

    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: FileManagerScreen(
          action: action,
          config: const {
            'hint': '筛选',
            'labels': {'clear': '清空', 'delete': '删除'},
            'card': 0xffffffff,
            'primary': 0xff000000,
            'background': 0xffffffff,
            'text': 0xff000000,
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('10.txt')).dy, lessThan(tester.getTopLeft(find.text('2.txt')).dy));
    await tester.enterText(find.byType(TextField), '2');
    await tester.pumpAndSettle();
    expect(find.text('10.txt'), findsNothing);
    await tester.tap(find.text('2.txt'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'revision': 1, 'index': 3});
    await tester.longPress(find.text('2.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'delete');
    expect(calls.last.arguments, {'revision': 1, 'index': 3});
    expect(find.text('2.txt'), findsNothing);
    expect(find.text('10.txt'), findsOneWidget);
    await tester.tap(find.text('..'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'revision': 3, 'index': 0});
    await tester.tap(find.text('root'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'path');
    expect(calls.last.arguments, {'revision': 3, 'index': 0});
  });
}
