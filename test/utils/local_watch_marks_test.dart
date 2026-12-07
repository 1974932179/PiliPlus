import 'dart:io';

import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/local_watch_marks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  const mid = 42;
  const bv = 'BV1WFoUY4EMd';
  final key = LocalLikeMarks.keyFor(mid, bv)!;
  late Directory temp;
  late LocalWatchMarks marks;
  late WatchPlaybackSession session;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('watch_marks_test_');
    Hive.init(temp.path);
    marks = LocalWatchMarks(await Hive.openBox<int>('localWatchMarks'));
    session = WatchPlaybackSession(marks, mid, bv);
  });
  tearDown(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  void tick(int at, int position, {bool eligible = true, double rate = 1}) {
    session.sample(
      now: Duration(milliseconds: at),
      position: Duration(milliseconds: position),
      rate: rate,
      eligible: eligible,
    );
  }

  test(
    'six and four seconds across pause and reopen; no premature badge',
    () async {
      final events = <BoxEvent>[];
      final sub = marks.watch(key).listen(events.add);
      // 5s with a 1s tail that has not reached the 2s checkpoint.
      for (var i = 0; i <= 5; i++) {
        tick(i * 1000, 45000 + i * 1000);
      }
      session.interrupt();
      tick(16000, 50000); // pause gap is not viewing time.
      tick(17000, 51000);
      session.interrupt();
      await marks.box.flush();
      expect(marks.box.get(key), 6000);
      expect(events, isEmpty);
      await sub.cancel();
      await marks.box.close();
      marks = LocalWatchMarks(await Hive.openBox<int>('localWatchMarks'));
      session = WatchPlaybackSession(marks, mid, bv);
      final notification = marks.watch(key).first;
      for (var i = 0; i < 4; i++) {
        tick(1000 * i, 98000 + i * 1000);
      }
      expect(marks.contains(key), isFalse);
      tick(4000, 102000);
      expect((await notification).value, LocalWatchMarks.thresholdMs);
      expect(marks.contains(key), isTrue);
      expect(marks.contains(LocalLikeMarks.keyFor(43, bv)!), isFalse);
      expect(
        marks.contains(LocalLikeMarks.keyFor(mid, 'BV1wFoUY4EMd')!),
        isFalse,
      );
      for (var i = 5; i <= 20; i++) {
        tick(1000 * i, 98000 + i * 1000);
      }
      expect(marks.box.get(key), 10000);
    },
  );

  test('opening, scrubbing, stalled clocks, source delays and inactivity do not earn time', () {
    tick(0, 0, eligible: false);
    tick(100, 300000, eligible: false); // initial saved seek / preload
    tick(200, 300000);
    tick(1200, 300000);
    tick(2200, 300000); // frozen player position
    tick(2300, 480000); // unannounced forward seek
    session.interrupt(); // known seek boundary
    tick(2400, 600000);
    tick(2401, 601000, eligible: false); // buffering / paused / wrong owner
    tick(20000, 620000, eligible: false);
    tick(20001, 620000);
    tick(40000, 640000); // long callback gap; no wall-clock shortcut
    tick(40010, 1000); // backward seek
    session.interrupt();
    expect(marks.box.get(key), isNull);
  });

  test('2x playback, repeats and short clips count real time only', () {
    for (var i = 0; i <= 4; ++i) {
      tick(i * 1000, i * 2000, rate: 2);
    }
    session.interrupt(); // the 8s clip ended, only 4 real seconds played
    expect(marks.box.get(key), 4000);
    for (var i = 0; i <= 3; ++i) {
      tick(10000 + i * 1000, i * 500, rate: 0.5);
    }
    session.interrupt();
    expect(marks.box.get(key), 7000);
    expect(marks.contains(key), isFalse);
    for (var i = 0; i <= 3; ++i) {
      tick(20000 + i * 1000, i * 1000);
    }
    expect(marks.contains(key), isTrue);
  });

  test(
    'anonymous, incognito, mixed accounts and malformed IDs are excluded',
    () async {
      expect(watchAccount(0, 0, 0), isNull);
      expect(watchAccount(mid, mid, 0), isNull);
      expect(watchAccount(mid, 0, mid), isNull);
      expect(watchAccount(mid, 41, mid), isNull);
      expect(watchAccount(mid, mid, 43), isNull);
      expect(watchAccount(mid, mid, mid), mid);
      await marks.addProgress(0, bv, const Duration(seconds: 10));
      await marks.addProgress(mid, 'av42', const Duration(seconds: 10));
      expect(marks.box.isEmpty, isTrue);

      tick(0, 0);
      tick(1000, 1000);
      tick(2000, 2000, eligible: false); // account changes mid-session
      tick(3000, 3000, eligible: false);
      expect(marks.box.get(key), 1000);
      expect(marks.box.get(LocalLikeMarks.keyFor(43, bv)!), isNull);
    },
  );
}
