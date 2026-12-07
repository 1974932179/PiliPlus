// Run with dart tool/btr_two_track_capacity_probe.dart [wifi] [shared] [high].
// Only literal loopback HTTP is used; no video identifiers or credentials.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/utils/btr/auto_concurrency.dart';
import 'package:PiliPlus/plugin/pl_player/utils/btr/range_proxy.dart';

const audioRate = 1200000, duration = 12;
const block = 16 * 1024, cap = 384 * 1024;

Future<void> main(List<String> args) async {
  final shared = args.contains('shared'), cellular = !args.contains('wifi');
  final videoRate = args.contains('high') ? 12500000 : 8500000;
  final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final clock = Stopwatch()..start();
  var nextFree = 0, videoActive = 0, peakVideo = 0, wire = 0;
  origin.listen((req) async {
    final audio = req.uri.path == '/a';
    final size = (audio ? audioRate : videoRate) * duration ~/ 8;
    final bytes = Uint8List(block)..fillRange(0, block, audio ? 13 : 27);
    if (!audio) peakVideo = max(peakVideo, ++videoActive);
    try {
      final m = RegExp(r'^bytes=(\d+)-(\d*)$')
          .firstMatch(req.headers.value('range') ?? 'bytes=0-')!;
      final start = int.parse(m[1]!);
      final end = min(size - 1, int.tryParse(m[2]!) ?? size - 1);
      final out = req.response
        ..statusCode = 206
        ..contentLength = end - start + 1
        ..bufferOutput = false;
      out.headers
        ..set('content-range', 'bytes $start-$end/$size')
        ..set('etag', audio ? '"track-a"' : '"track-v"');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      for (var off = start; off <= end; off += block) {
        final n = min(block, end - off + 1);
        final now = clock.elapsedMicroseconds, us = n * 1000000 ~/ cap;
        final wait = shared ? (nextFree = max(nextFree, now) + us) - now : us;
        await Future<void>.delayed(Duration(microseconds: wait));
        out.add(n == block ? bytes : Uint8List.sublistView(bytes, 0, n));
        await out.flush();
        wire += n;
      }
    } on SocketException {
      // Expected when one redundant/probe request loses.
    } on HttpException {
      // Expected when closing the proxy.
    } finally {
      if (!audio) videoActive--;
      await req.response.close().catchError((Object _) {});
    }
  });
  final policy = RipperAutoConcurrency(
    cellular: cellular,
    videoBitsPerSecond: videoRate,
    audioBitsPerSecond: audioRate,
  );
  final proxy = RipperRangeProxy(
    fixture: true,
    userAgent: 'loopback-fixture',
    autoConcurrency: policy,
  );
  final reader = HttpClient()..findProxy = (_) => 'DIRECT';
  final elapsed = Stopwatch();
  final got = [0, 0], finished = [0, 0];
  Timer? feedback;
  try {
    await proxy.start();
    final base = Uri.parse('http://127.0.0.1:${origin.port}/');
    final targets = [
      proxy.registerCandidates([base.resolve('v')]),
      proxy.registerCandidates([base.resolve('a')], isAudio: true),
    ];
    double playable() => min(got[0] * 8 / videoRate, got[1] * 8 / audioRate);
    var playhead = 0.0, lastMs = 0;
    final budgets = [policy.threads];
    elapsed.start();
    feedback = Timer.periodic(const Duration(milliseconds: 950), (_) {
      final ms = elapsed.elapsedMilliseconds;
      playhead = min(playable(), playhead + (ms - lastMs) / 1000);
      lastMs = ms;
      policy.buffer(max(0, playable() - playhead), true);
      if (budgets.last != policy.threads) budgets.add(policy.threads);
      if (args.contains('trace')) {
        stdout.writeln(
          'ms=$ms useful=${policy.usefulBitsPerSecond} '
          'budget=${policy.threads} ${policy.lastDecision}',
        );
      }
    });
    await Future.wait(
      List.generate(2, (i) async {
        final req = await reader.getUrl(Uri.parse(targets[i]));
        req.headers.set('range', 'bytes=0-');
        final response = await req.close();
        if (response.statusCode != 206) throw StateError('status');
        await for (final bytes in response) {
          if (bytes.isEmpty ||
              bytes.first != (i == 0 ? 27 : 13) ||
              bytes.last != bytes.first) {
            throw StateError('track mixup');
          }
          got[i] += bytes.length;
        }
        if (got[i] != (i == 0 ? videoRate : audioRate) * duration ~/ 8) {
          throw StateError('incomplete track $i');
        }
        finished[i] = elapsed.elapsedMilliseconds;
      }),
    );
    final rates = List.generate(2, (i) => got[i] * 8 / finished[i] / 1000);
    final wireRatio = wire / (got[0] + got[1]);
    stdout.writeln(
      'shared=$shared cellular=$cellular '
      'video_Mbps=${rates[0].toStringAsFixed(2)} '
      'audio_Mbps=${rates[1].toStringAsFixed(2)} peak_video=$peakVideo '
      'wire_ratio=${wireRatio.toStringAsFixed(3)} '
      'budgets=${budgets.join(">")} final=${policy.lastDecision}',
    );
    if (!shared &&
        (rates[0] < videoRate / 1e6 * 1.1 ||
            rates[1] < audioRate / 1e6 * 1.1)) {
      throw StateError('insufficient useful throughput for unchanged tracks');
    }
    if (wireRatio > 1.12) throw StateError('excess duplicate bytes');
    if (shared && (budgets.length > 3 || policy.threads != budgets.first)) {
      throw StateError('did not release ineffective shared-cap trial');
    }
  } finally {
    feedback?.cancel();
    reader.close(force: true);
    proxy.close();
    await origin.close(force: true);
  }
}
