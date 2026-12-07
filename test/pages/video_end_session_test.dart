import 'dart:async';

import 'package:PiliPlus/pages/video/models/video_end_session.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = (bvid: 'A', cid: 1);
  const anotherPart = (bvid: 'A', cid: 2);
  const anotherVideo = (bvid: 'B', cid: 1);

  test(
    'pause stops; repeat uses replay; playlists stop only at the end',
    () async {
      var replays = 0;
      Future<bool> stops(PlayRepeat mode, [bool? advanced]) =>
          stopsOnCurrentVideo(
            mode,
            replay: () => replays++,
            next: () => advanced ?? (throw StateError('unexpected next')),
          );
      expect(await stops(PlayRepeat.pause), true);
      expect(await stops(PlayRepeat.singleCycle), false);
      expect(replays, 1);
      for (final mode in [
        PlayRepeat.listOrder,
        PlayRepeat.listCycle,
        PlayRepeat.autoPlayRelated,
      ]) {
        expect(await stops(mode, true), false);
        expect(await stops(mode, false), true);
      }
    },
  );

  test(
    'late related result cannot flash the end screen or overwrite a new part',
    () async {
      final session = VideoEndSession();
      addTearDown(session.dispose);
      final ticket = session.begin(source)!;
      final related = Completer<bool>();
      final stopped = stopsOnCurrentVideo(
        PlayRepeat.autoPlayRelated,
        replay: () => fail('unexpected replay'),
        next: () => related.future,
      );
      expect(session.begin(source), isNull); // duplicate EOF
      expect(session.value, isNull);
      expect(session.accepts(ticket, anotherPart), false);
      expect(session.accepts(ticket, anotherVideo), false);
      final nextTicket = session.begin(anotherPart)!;
      related.complete(false);
      if (await stopped) session.finish(ticket, anotherPart);
      expect(session.value, isNull);
      session.finish(nextTicket, anotherPart);
      expect(session.value, anotherPart);
    },
  );

  test(
    'dismiss consumes EOF; replay, seek, or leaving invalidate pending work',
    () {
      final session = VideoEndSession();
      addTearDown(session.dispose);
      final ticket = session.begin(source)!;
      session
        ..finish(ticket, source)
        ..dismiss();
      expect(session.value, isNull);
      expect(session.begin(source), isNull);
      session.restart();
      final next = session.begin(source)!;
      expect(session.accepts(ticket, source), false);
      session.finish(next, source);
      expect(session.value, source);
      session.restart();
      expect(session.value, isNull);
      expect(session.accepts(next, source), false);
    },
  );
}
