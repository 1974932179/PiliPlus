/// Counts only ordered media bytes flushed to the local player. No identifiers
/// or URLs are retained. A gap is timed only while waiting on upstream, not
/// while mpv is paused, its socket is backpressured, or there is no request.
final class BtrTrackHealth {
  BtrTrackHealth({int Function()? now})
    : _now = now ?? (() => _clock.elapsedMilliseconds);
  static final _clock = Stopwatch()..start();
  final int Function() _now;
  final _video = _Lane(), _audio = _Lane();
  _Lane _lane(bool audio) => audio ? _audio : _video;
  late int _lastSample = _now();

  void begin(bool audio, Object job) {
    final lane = _lane(audio);
    lane.owner = job;
    lane.waitStart = _now();
  }

  void waiting(bool audio, Object job, bool value) {
    final lane = _lane(audio);
    if (!identical(lane.owner, job)) return;
    if (value) {
      lane.waitStart ??= _now();
    } else if (lane.waitStart case final start?) {
      final elapsed = _now() - start;
      if (elapsed > lane.peakMs) lane.peakMs = elapsed;
      lane.waitStart = null;
    }
  }

  void flushed(bool audio, Object job, int bytes) {
    final lane = _lane(audio);
    if (identical(lane.owner, job)) lane.bytes += bytes;
  }

  void end(bool audio, Object job) {
    final lane = _lane(audio);
    if (!identical(lane.owner, job)) return;
    waiting(audio, job, false);
    lane.owner = null;
  }

  /// Called once at installation to seed the first interval; then once/window.
  ({int videoKbps, int audioKbps, int videoWaitMs, int audioWaitMs}) sample() {
    final now = _now();
    final ms = now - _lastSample;
    (int, int) take(_Lane lane) {
      final rate = ms <= 0 ? 0 : (lane.bytes * 8 / ms).round();
      final waiting = lane.waitStart;
      final current = waiting == null ? 0 : now - waiting;
      final peak = current > lane.peakMs ? current : lane.peakMs;
      lane.bytes = 0;
      lane.peakMs = 0;
      return (rate, peak);
    }

    _lastSample = now;
    final (v, vw) = take(_video);
    final (a, aw) = take(_audio);
    return (videoKbps: v, audioKbps: a, videoWaitMs: vw, audioWaitMs: aw);
  }
}

final class _Lane {
  Object? owner;
  int? waitStart;
  int bytes = 0;
  int peakMs = 0;
}
