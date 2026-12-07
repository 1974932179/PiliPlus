import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/utils/btr/auto_concurrency.dart';

void check(bool value, String msg) {
  if (!value) throw StateError(msg);
}

/// No elapsed real time, platform calls, or external HTTP. Exercise the same
/// progress cadence as the player: media-time events jitter around one second;
/// completions of useful pieces are a different clock.
void main() {
  for (final mobile in [true, false]) {
    var ms = 0;
    final c = RipperAutoConcurrency(
      cellular: mobile,
      videoBitsPerSecond: 8500000,
      audioBitsPerSecond: 1200000,
      now: () => ms,
    )..newSession();
    final base = c.threads;
    check(base == 6, 'bounded initial split');
    void tick(int kbps, {double ahead = 3}) {
      // Alternating cadence triggers the old 1000..1250ms blind spot.
      final step = (ms % 2000 == 0) ? 925 : 1075;
      ms += step;
      c
        ..delivered(kbps * step ~/ 8)
        ..buffer(ahead, true);
    }

    for (var i = 0; i < 5; i++) {
      tick(4500, ahead: 14);
    }
    var maxSeen = base;
    for (var i = 0; i < 40; i++) {
      tick(4500);
      if (i % 3 == 0) c.stall(); // cannot jump over cooldown
      if (c.threads > maxSeen) maxSeen = c.threads;
    }
    check(
      maxSeen == 8 && c.threads == base && c.lastDecision == 'no-gain',
      'a shared cap needs one trial only; $base/$maxSeen/${c.threads}',
    );
    c.newSession();
    for (var i = 0; i < 10; i++) {
      tick(4500);
      c.stall();
    }
    check(c.threads == base, 'seek must respect no-gain rest');
    ms += 92000;
    c.newSession();
    for (var i = 0; i < 7; i++) {
      tick(6000, ahead: 16);
    }
    for (var i = 0; i < 12; i++) {
      tick(c.threads > base ? 11000 : 6000, ahead: 4);
    }
    check(
      c.threads == 8,
      'gain should be retained ($mobile: ${c.threads}, '
      '${c.lastDecision}, ${c.usefulBitsPerSecond})',
    );
    check(c.usefulBitsPerSecond >= 9000000, 'rate is bits/second');
    c.pushback();
    final deniedLimit = c.threads;
    c.newSession();
    for (var i = 0; i < 18; i++) {
      tick(4500);
      c.stall();
    }
    check(c.threads <= deniedLimit, 'never escalate past server backoff');
    final cheap = RipperAutoConcurrency(
      cellular: mobile,
      videoBitsPerSecond: 650000,
      now: () => ms,
    )..newSession();
    check(cheap.threads == 4, 'low-rate material did not start at max');
    ms += 15000;
    cheap.buffer(25, true);
    check(cheap.threads <= 4, 'can release lanes with ample headroom');
  }
  stdout.writeln(
    'PASS: jitter, useful gain, shared-cap rollback, cooldown & seek, '
    'server refusal, low-rate headroom on cellular and WiFi',
  );
}
