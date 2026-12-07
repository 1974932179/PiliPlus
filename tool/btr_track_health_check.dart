import '../lib/plugin/pl_player/utils/btr/track_health.dart';

void main() {
  var ms = 0;
  final h = BtrTrackHealth(now: () => ms)..sample();
  void check(bool ok) {
    if (!ok) throw StateError('Incorrect per-track delivery or wait');
  }

  final video = Object(), oldAudio = Object(), audio = Object();
  h.begin(false, video);
  h.begin(true, oldAudio);
  ms = 2000;
  h.waiting(false, video, false);
  h.flushed(false, video, 1000000);
  h.begin(true, audio);
  h.end(true, oldAudio);
  h.flushed(true, oldAudio, 999999);
  ms = 5000;
  var s = h.sample();
  check(s.videoKbps == 1600 && s.audioKbps == 0);
  check(s.videoWaitMs == 2000 && s.audioWaitMs == 3000);
  h.waiting(true, audio, false);
  h.flushed(true, audio, 250000);
  h.end(true, audio);
  ms = 10000;
  s = h.sample();
  check(s.videoKbps == 0 && s.audioKbps == 400);
  check(s.videoWaitMs == 0 && s.audioWaitMs == 3000);
  ms = 15000;
  s = h.sample();
  check(s.audioWaitMs == 0 && s.videoWaitMs == 0);
  print('PASS useful per-track rates, pending-vs-idle waits, seek ownership');
}
