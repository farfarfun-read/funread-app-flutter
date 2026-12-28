import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/transfers.dart';

void main() {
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
