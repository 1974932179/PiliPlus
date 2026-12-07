import 'dart:async' show unawaited;
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:hive_ce/hive.dart';

/// Local-only milliseconds of playback, capped once the badge is earned.
/// No titles, locations, URLs, timestamps or remote-history import.
final class LocalWatchMarks {
  LocalWatchMarks(this.box);

  static const thresholdMs = 10000;
  final Box<int> box;

  int _saved(String key) => box.isOpen ? box.get(key) ?? 0 : 0;
  bool contains(String key) => _saved(key) >= thresholdMs;

  Stream<BoxEvent> watch(String key) => box
      .watch(key: key)
      .where(
        (e) => e.deleted || e.value == thresholdMs,
      );

  Future<void> addProgress(int accountId, String bvid, Duration amount) async {
    final key = LocalLikeMarks.keyFor(accountId, bvid);
    if (key == null || amount.inMilliseconds <= 0 || !box.isOpen) return;
    final saved = _saved(key);
    if (saved >= thresholdMs) return;
    try {
      await box.put(key, math.min(thresholdMs, saved + amount.inMilliseconds));
    } catch (_) {
      // A storage failure must never interrupt playback or log a viewing ID.
      developer.log('Could not save watch progress', name: 'LocalWatchMarks');
    }
  }
}

/// Attribution is fixed when a media source opens. Mixed/guest/anonymous
/// account roles must not write history to the visible main account.
int? watchAccount(int main, int video, int heartbeat) =>
    main > 0 && main == video && main == heartbeat ? main : null;

/// A single native player / opened source owns this sampler. The first sample
/// is only an anchor (including resumes from a saved position). A checkpoint
/// records the smaller of elapsed real time and rate-adjusted media progress.
final class WatchPlaybackSession {
  WatchPlaybackSession(this.marks, this.accountId, this.bvid)
    : _key = LocalLikeMarks.keyFor(accountId, bvid);

  final LocalWatchMarks marks;
  final int accountId;
  final String bvid;
  final String? _key;
  int? _at, _pos;
  double _speed = 1;
  int _wallUs = 0, _mediaUs = 0;
  static const _checkpointUs = 2000000;
  bool _done = false;
  bool get finished => _done;

  void interrupt() {
    _flush();
    _at = _pos = null;
  }

  void _flush() {
    final earned = math.min(_wallUs, _mediaUs);
    _wallUs = _mediaUs = 0;
    if (earned >= 1000) {
      unawaited(
        marks.addProgress(accountId, bvid, Duration(microseconds: earned)),
      );
    }
  }

  void sample({
    required Duration now,
    required Duration position,
    required double rate,
    required bool eligible,
  }) {
    final key = _key;
    if (key == null || _done) return;
    if (!eligible || !rate.isFinite || rate <= 0 || position.isNegative) {
      interrupt();
      return;
    }
    if (marks.contains(key)) {
      _done = true;
      return;
    }
    final t = now.inMicroseconds, p = position.inMicroseconds;
    final previousT = _at, previousP = _pos;
    if (previousT == null || previousP == null || _speed != rate) {
      interrupt();
      _at = t;
      _pos = p;
      _speed = rate;
      return;
    }
    final elapsed = t - previousT;
    final delta = p - previousP;
    // Ignore duplicate clock notifications; after a long stall, an advancing
    // notification must establish a fresh anchor, not credit the entire gap.
    if (delta == 0 && elapsed >= 0 && elapsed <= 3000000) return;
    _at = t;
    _pos = p;
    if (elapsed <= 0 ||
        elapsed > 3000000 ||
        delta <= 0 ||
        delta > (elapsed * rate + 250000)) {
      _flush();
      return;
    }
    _wallUs += elapsed;
    _mediaUs += (delta / rate).round();
    final earned = math.min(_wallUs, _mediaUs);
    if (earned >= _checkpointUs ||
        marks._saved(key) * 1000 + earned >=
            LocalWatchMarks.thresholdMs * 1000) {
      _flush();
    }
  }
}
