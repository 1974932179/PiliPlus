// Bilibili-thread-ripper 2026.10.7.1 createAutoConcurrency, MIT.
import 'dart:math';

/// One controller per relay. Count useful completed pieces, not duplicate or
/// failed attempts. A rate-limited connection and a rate-limited *link* need
/// different responses to the same low-buffer signal.
class RipperAutoConcurrency {
  RipperAutoConcurrency({
    int Function()? now,
    required this.cellular,
    this.videoBitsPerSecond,
    this.audioBitsPerSecond,
  }) : ladder = cellular ? const [2, 4, 6, 8] : const [4, 6, 8, 12],
       _now = now ?? (() => _clock.elapsedMilliseconds);
  static final _clock = Stopwatch()..start();
  final int Function() _now;
  final List<int> ladder;
  final bool cellular;
  final int? videoBitsPerSecond, audioBitsPerSecond;
  void Function()? onChanged;
  int _level = 0;
  int _changedAt = 0;
  int _activityAt = -1000000;
  int? _pressureSince;
  int _windowStart = 0;
  int _completedBytes = 0;
  bool _saturated = false;
  int _saturatedSince = 0;
  final _rests = <int, ({int until, bool hard})>{};
  final _buckets = <({int at, int bytes})>[];
  final _spans = <({int from, int to})>[];
  final _ahead = <({int at, double seconds})>[];
  _Trial? _trial;
  int get threads => ladder[_level];
  String _lastDecision = 'start';
  String get lastDecision => _lastDecision;
  int get usefulBitsPerSecond => (_throughput(_now()) * 8).round();
  int get _target => max(0, videoBitsPerSecond ?? 0) == 0
      ? 0
      : videoBitsPerSecond! + max(0, audioBitsPerSecond ?? 0);

  // At totals 2/4/6/8/12 the proxy can keep 1/2/4/6/8 normal video
  // pieces in flight while leaving time for the audio and a rescue request.
  // Do not start small clips at a high budget or every high-rate clip at max.
  int get _startTotal => switch (_target) {
    0 => cellular ? 6 : 8,
    <= 2500000 => 4,
    >= 13000000 => 8,
    _ => 6,
  };

  double _throughput(int at) {
    _buckets.removeWhere((b) => at - b.at >= 5000);
    if (_buckets.isEmpty) return 0;
    return _buckets.fold(0, (sum, b) => sum + b.bytes) *
        1000 /
        (at - _windowStart).clamp(1000, 5000);
  }

  double _saturation(int at) {
    final from = at - 5000;
    _spans.removeWhere((span) => span.to <= from);
    var busy = _spans.fold(
      0,
      (sum, span) => sum + max(0, span.to - max(span.from, from)),
    );
    if (_saturated) busy += max(0, at - max(_saturatedSince, from));
    return min(1, busy / 5000);
  }

  void _setLevel(int level, _Trial? trial, String reason) {
    _level = level;
    _changedAt = _now();
    _pressureSince = null;
    _trial = trial;
    _lastDecision = reason;
    onChanged?.call();
  }

  bool _stepUp(String reason) {
    final at = _now();
    _rests.removeWhere((_, rest) => rest.until <= at);
    final next = _level + 1;
    if (at - _changedAt < 3500 ||
        // The first 206 response, headers and initial small pieces depress a
        // cold rate. Take a settled reference before a speculative trial;
        // an actual player underrun is allowed to react sooner.
        (reason != 'stall-trial' && at - _windowStart < 7500) ||
        _trial != null ||
        _rests[_level]?.hard == true ||
        next >= ladder.length ||
        _rests.containsKey(next)) {
      return false;
    }
    _setLevel(
      next,
      _Trial(_level, next, at, _throughput(at), _completedBytes),
      reason,
    );
    return true;
  }

  void delivered(int bytes) {
    if (bytes <= 0) return;
    _completedBytes += bytes;
    final at = _now();
    _activityAt = at;
    if (_buckets.isNotEmpty && at - _buckets.last.at < 250) {
      final last = _buckets.removeLast();
      _buckets.add((at: last.at, bytes: last.bytes + bytes));
    } else {
      _buckets.add((at: at, bytes: bytes));
    }
    _buckets.removeWhere((b) => at - b.at >= 5000);
    _evaluateTrial(at);
  }

  void _evaluateTrial(int at) {
    final trial = _trial;
    if (trial == null || at - trial.at < 9000) return;
    _trial = null;
    // Completed pieces can arrive in bunches. Require a gain across the
    // whole trial as well as the final window, not just a favourable burst.
    final rate = min(
      _throughput(at),
      (_completedBytes - trial.firstBytes) * 1000 / (at - trial.at),
    );
    // Spare slots (especially the reserved hedge slot) do not prove absence
    // of demand. Judge the *outcome* even when there was no queued waiter.
    // Do not infer insufficient transport from an intentionally full cache.
    if ((_ahead.lastOrNull?.seconds ?? 0) >= 15) {
      _setLevel(trial.from, null, 'buffer-full');
    } else if (rate <= trial.baseline * 1.18) {
      _rests[trial.level] = (until: at + 90000, hard: false);
      _setLevel(trial.from, null, 'no-gain');
    } else {
      _lastDecision = 'gain';
    }
  }

  void activity() => _activityAt = _now();

  void demand(int active, int limit, int queued) {
    final saturated = active >= limit && queued > 0;
    if (_saturated == saturated) return;
    final at = _now();
    if (_saturated) _spans.add((from: _saturatedSince, to: at));
    _saturated = saturated;
    _saturatedSince = at;
    _saturation(at);
  }

  bool stall() {
    _evaluateTrial(_now());
    return _stepUp('stall-trial');
  }

  /// [cacheFull]: mpv's cache holds all it may, a limit that can sit below 15 s.
  bool buffer(double ahead, bool playing, {bool Function()? cacheFull}) {
    final at = _now();
    if (!ahead.isFinite || ahead < 0) return false;
    _ahead.add((at: at, seconds: ahead));
    _ahead.removeWhere((s) => at - s.at > 4000);
    _evaluateTrial(at);
    if (_trial == null &&
        _level > 0 &&
        at - _changedAt >= 12000 &&
        playing &&
        (ahead >= 20 || (cacheFull?.call() ?? false))) {
      // Actual playable headroom is the signal to release slots. Fade slowly
      // so one short burst cannot discard the entire working budget.
      _setLevel(_level - 1, null, 'headroom');
      return false;
    }
    final earlier = _ahead.where((s) => at - s.at >= 850).firstOrNull;
    final pressed =
        playing &&
        at - _activityAt <= 3500 &&
        ahead < 10 &&
        earlier != null &&
        // A steady small buffer is fine if useful traffic already exceeds
        // the selected streams. If the buffer is visibly draining, nominal
        // averages may understate the bitrate of this part of the video.
        (_target <= 0 ||
            usefulBitsPerSecond < _target * 1.10 ||
            ahead < earlier.seconds - .4) &&
        ahead <= earlier.seconds + (at - earlier.at) / 5000;
    if (!pressed) {
      _pressureSince = null;
      return false;
    }
    _pressureSince ??= at;
    return at - _pressureSince! >= 1500 && _stepUp('buffer-trial');
  }

  bool slow() => _saturation(_now()) >= .6 && _stepUp('slow-trial');

  void pushback() {
    _rests[_level] = (until: _now() + 180000, hard: true);
    _setLevel(max(0, _level - 1), null, 'server-backoff');
  }

  void newSession() {
    final at = _now();
    _ahead.clear();
    _pressureSince = null;
    _trial = null;
    _buckets.clear();
    _spans.clear();
    if (_saturated) _saturatedSince = at;
    _windowStart = at;
    _completedBytes = 0;
    _rests.removeWhere((_, rest) => rest.until <= at);
    var target = 0;
    while (target + 1 < ladder.length &&
        ladder[target] < _startTotal &&
        !_rests.containsKey(target) &&
        !_rests.containsKey(target + 1)) {
      target++;
    }
    _setLevel(target, null, 'start');
  }
}

class _Trial {
  _Trial(this.from, this.level, this.at, this.baseline, this.firstBytes);
  final int from;
  final int level;
  final int at;
  final double baseline;
  final int firstBytes;
}
