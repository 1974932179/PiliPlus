// A/V regression: a late, interrupted audio response on the only eligible
// origin, while that same origin continues delivering subsequent ranges.
// dart tool/btr_ordered_audio_check.dart   (loopback only, no account or CDN)
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/utils/btr/range_proxy.dart';

const kib = 1024, length = 4096 * kib;
int value(int offset, bool audio) => (offset ~/ 307 + (audio ? 17 : 39)) & 255;

enum _Case { stuckSocket, sharedOutage, weakValidator }

Future<void> main() async {
  await Future.wait(_Case.values.map(_run));
}

Future<void> _run(_Case mode) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  final servers = <HttpServer>[];
  final proxy = RipperRangeProxy(
    userAgent: 'ordered-audio-fixture',
    fixture: true,
    concurrency: 4,
  );
  int? blockedStart, blockedEnd;
  var laterFinished = false, suffixes = 0, duplicates = 0;
  final sharedOutage = Completer<void>();
  final audioRanges = <(int, int)>{};
  var closed = false;
  Future<void> serve(HttpRequest request) async {
    final response = request.response;
    try {
      final audio = request.uri.path == '/audio';
      final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(
        request.headers.value('range') ?? '',
      )!;
      final lo = int.parse(match[1]!), hi = int.parse(match[2]!);
      final block = audio && lo >= 512 * kib && blockedStart == null;
      if (block) {
        blockedStart = lo;
        blockedEnd = hi;
      } else if (audio &&
          blockedStart != null &&
          lo > blockedStart! &&
          lo <= blockedEnd! &&
          hi == blockedEnd) {
        if (!laterFinished) {
          throw StateError('speculation during shared outage');
        }
        suffixes++;
      }
      if (mode == _Case.sharedOutage &&
          audio &&
          blockedEnd != null &&
          lo > blockedEnd!) {
        await sharedOutage.future;
      }
      if (audio && !audioRanges.add((lo, hi))) duplicates++;
      response
        ..statusCode = 206
        ..bufferOutput = false
        ..contentLength = hi - lo + 1;
      response.headers
        ..set('content-range', 'bytes $lo-$hi/$length')
        ..set(
          'etag',
          audio
              ? mode == _Case.weakValidator
                    ? 'W/"audio"'
                    : '"audio"'
              : '"video"',
        );
      for (var offset = lo; offset <= hi && !closed; offset += 32 * kib) {
        if (block && offset == lo + 64 * kib) {
          await Future<void>.delayed(const Duration(milliseconds: 3200));
          sharedOutage.complete();
        }
        await Future<void>.delayed(Duration(milliseconds: audio ? 12 : 28));
        if (closed) return;
        final bytes = Uint8List(min(32 * kib, hi + 1 - offset));
        for (var i = 0; i < bytes.length; i++) {
          bytes[i] = value(offset + i, audio);
        }
        response.add(bytes);
        await response.flush();
      }
      if (audio && blockedEnd != null && lo > blockedEnd!) laterFinished = true;
    } on SocketException {
      // Closing a losing attempt is expected.
    } on HttpException {
      // The client closed its range.
    } finally {
      try {
        await response.close();
      } on Object {
        /* disconnected */
      }
    }
  }

  Future<int> read(String address, bool audio) async {
    final request = await client.getUrl(Uri.parse(address));
    request.headers.set('range', 'bytes=0-');
    final response = await request.close();
    if (response.statusCode != 206 || response.contentLength != length) {
      throw StateError('invalid downstream range');
    }
    final clock = Stopwatch()..start();
    var count = 0, last = 0, gap = 0;
    await for (final chunk in response.timeout(const Duration(seconds: 9))) {
      final now = clock.elapsedMilliseconds;
      if (count > 0) gap = max(gap, now - last);
      last = now;
      for (final b in chunk) {
        if (b != value(count++, audio)) throw StateError('incorrect bytes');
      }
    }
    if (count != length) throw StateError('truncated');
    return gap;
  }

  try {
    for (var i = 0; i < 2; i++) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      servers.add(server);
      server.listen(serve);
    }
    await proxy.start();
    Uri url(int port, String path) => Uri.http('127.0.0.1:$port', path);
    final video = proxy.registerCandidates([
      for (final s in servers) url(s.port, '/video'),
    ]);
    final audio = proxy.registerCandidates([
      url(servers.first.port, '/audio'),
    ], isAudio: true);
    final gaps = await Future.wait([read(video, false), read(audio, true)]);
    stdout.writeln(
      'ordered audio ${mode.name}: gap=${gaps.last}ms laterFinished=$laterFinished '
      'verifiedSuffix=$suffixes repeatedRanges=$duplicates',
    );
    if (!laterFinished ||
        duplicates != 0 ||
        (mode == _Case.stuckSocket
            ? suffixes != 1 || gaps.last >= 2200
            : suffixes != 0)) {
      throw StateError('audio blocked despite an available healthy connection');
    }
  } finally {
    closed = true;
    client.close(force: true);
    proxy.close();
    for (final server in servers) {
      await server.close(force: true);
    }
  }
}
