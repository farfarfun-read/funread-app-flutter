import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/playback_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('通知封面缩为 PNG，私有目录只清理自己生成的文件，损坏或空封面用原版图标', () async {
    final cache = await Directory.systemTemp.createTemp('funread-test-');
    addTearDown(() => cache.delete(recursive: true));
    final folder = await Directory('${cache.path}/funread-playback').create();
    final stale = await File('${folder.path}/cover-${'a' * 32}.png').writeAsString('old');
    final other = await File('${folder.path}/cover-user.png').writeAsString('keep');
    final link = await Link('${folder.path}/cover-${'b' * 32}.png').create(other.path);
    final covers = PlaybackArtwork(cache: () async => cache);
    final raw = await File('assets/image_cover_default.jpg').readAsBytes();
    final icon = await File('assets/icon_read_book.png').readAsBytes();
    final uri = await covers.load(Future.value(raw));
    expect(uri?.scheme, 'file');
    expect(covers.uri, uri);
    final file = File.fromUri(uri!);
    expect(await file.parent.resolveSymbolicLinks(), await folder.resolveSymbolicLinks());
    expect(await stale.exists(), false);
    expect(await link.exists(), true);
    expect(await other.readAsString(), 'keep');
    final png = await file.readAsBytes();
    expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final header = ByteData.sublistView(png);
    expect(header.getUint32(16), 213);
    expect(header.getUint32(20), 320);
    expect(covers.preview, png);
    for (final data in [null, Uint8List.fromList([1, 2, 3]), Uint8List(8 * 1024 * 1024 + 1)]) {
      final prior = File.fromUri(covers.uri!);
      final replacement = await covers.load(data == null ? null : Future.value(data));
      expect(await prior.exists(), false);
      expect(await File.fromUri(replacement!).readAsBytes(), icon);
      expect(covers.preview, isNull);
    }
    final latest = File.fromUri(covers.uri!);
    await covers.clear();
    expect(covers.uri, isNull);
    expect(await latest.exists(), false);
    expect(await link.exists(), true);
    expect(await other.readAsString(), 'keep');
  });

  test('迟到的通知封面不会覆盖新书或在停止播放后写入文件', () async {
    final cache = await Directory.systemTemp.createTemp('funread-test-');
    addTearDown(() => cache.delete(recursive: true));
    final covers = PlaybackArtwork(cache: () async => cache);
    final paused = Completer<Uint8List>();
    final old = covers.load(paused.future);
    final latest = await covers.load(null);
    paused.complete(await File('assets/image_cover_default.jpg').readAsBytes());
    expect(await old, isNull);
    expect(covers.uri, latest);
    expect(covers.preview, isNull);
    final pending = Completer<Uint8List>();
    final stopped = covers.load(pending.future);
    await covers.clear();
    pending.complete(Uint8List(0));
    expect(await stopped, isNull);
    expect(covers.uri, isNull);
    expect(await File.fromUri(latest!).parent.list().toList(), isEmpty);
  });

  test('通知缓存不跟随同名目录链接', () async {
    final cache = await Directory.systemTemp.createTemp('funread-test-');
    addTearDown(() => cache.delete(recursive: true));
    final outside = await Directory('${cache.path}/outside').create();
    await Link('${cache.path}/funread-playback').create(outside.path);
    final covers = PlaybackArtwork(cache: () async => cache);
    await expectLater(covers.load(null), throwsA(isA<FileSystemException>()));
    expect(await outside.list().toList(), isEmpty);
  });
}
