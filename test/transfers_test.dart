import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/transfers.dart';

void main() {
  test('timeout cancels active owners once and ignores a late event after restart', () async {
    final expired = <int>[];
    final tasks = Transfers((_) async {});
    for (final id in [1, 2, 3]) {
      await tasks.set(id, 'job', onTimeout: () => expired.add(id));
    }
    await tasks.set(2, null);
    await tasks.expire(() async => false);
    await tasks.expire(() async => false);
    expect(expired, [1, 3]);
    await tasks.set(4, 'job', onTimeout: () => expired.add(4));
    await tasks.expire(() async => true);
    expect(expired, [1, 3]);
    await tasks.expire(() async => false);
    expect(expired.last, 4);
  });

  test('concurrent downloads and web share one notification until the last stop', () async {
    final events = <String?>[];
    final tasks = Transfers((text) async {
      if (text == 'denied') throw const FormatException();
      events.add(text);
    });
    await expectLater(tasks.set(1, 'denied'), throwsFormatException);
    await Future.wait([
      tasks.set(1, 'web'), tasks.set(2, 'download'), tasks.set(3, 'download'),
      tasks.set(2, null), tasks.set(1, null), tasks.set(3, null), tasks.set(3, null),
    ]);
    expect(events, ['web', 'web、download', 'web、download', 'web、download', 'download', null]);
  });
}
