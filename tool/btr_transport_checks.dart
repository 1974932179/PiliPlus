// Offline outer-boundary checks. No account, app data, DNS or CDN required.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../lib/plugin/pl_player/utils/btr/btr_vod_relay.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = Uri.parse('http://127.0.0.1:${server.port}/media');
  final media = Uint8List.fromList(
    List.generate(2 * 1024 * 1024, (i) => i * 17 % 251),
  );
  var upstream = 0, quarantined = 0;
  server.listen((q) async {
    final r = q.response;
    try {
      upstream++;
      switch (q.uri.path) {
        case '/deny':
          r.statusCode = 429;
          return;
        case '/redirect':
          r.statusCode = 302;
          r.headers.set(
            'location',
            'http://localhost:${server.port}/quarantine',
          );
          return;
        case '/quarantine':
          quarantined++;
          return;
      }
      final m = RegExp(r'^bytes=(\d+)-(\d+)$')
          .firstMatch(q.headers.value('range') ?? '')!;
      final start = int.parse(m[1]!),
          end = min(int.parse(m[2]!), media.length - 1);
      r.statusCode = 206;
      r.headers.set('etag', '"strong-test"');
      r.headers.set('content-range', 'bytes $start-$end/${media.length}');
      r.contentLength = end - start + 1;
      r.add(Uint8List.sublistView(media, start, end + 1));
    } finally {
      try {
        await r.close();
      } on Object {
        /* cancelled request */
      }
    }
  });
  final c = HttpClient()..findProxy = (_) => 'DIRECT';
  Future<void> rejects(Future<BtrVodRelay> future) async {
    try {
      final accidentallyAllowed = await future;
      await accidentallyAllowed.close();
    } on FormatException {
      return;
    }
    throw StateError('unexpectedly accepted destination');
  }

  try {
    await rejects(
      BtrVodRelay.start(video: [base], cellular: false, userAgent: 'fixture'),
    );
    await rejects(
      BtrVodRelay.startFixture(video: [Uri.parse('https://example.org/a')]),
    );
    var routes = 0;
    final relay = await BtrVodRelay.startFixture(
      video: [base],
      onActiveRoutes: (n) => routes = n,
    );
    try {
      Future<int> status(String method, Uri uri, {String? host}) async {
        final req = await c.openUrl(method, uri);
        if (host != null) req.headers.set('host', host);
        final r = await req.close();
        await r.drain<void>();
        return r.statusCode;
      }

      check(
        await status('GET', relay.videoUri.replace(query: 'anything')) == 404,
        'query accepted',
      );
      check(await status('POST', relay.videoUri) == 405, 'verb accepted');
      check(
        await status('GET', relay.videoUri, host: 'invalid.test') == 404,
        'host accepted',
      );
      check(upstream == 0, 'invalid request reached upstream');
      final req = await c.getUrl(relay.videoUri);
      req.headers.set('range', 'bytes=-4096');
      final r = await req.close();
      final read = BytesBuilder();
      await r.forEach(read.add);
      final bytes = read.takeBytes();
      check(r.statusCode == 206 && bytes.length == 4096, 'bad seek');
      for (var i = 0; i < bytes.length; i++) {
        check(bytes[i] == media[media.length - bytes.length + i], 'bad suffix');
      }
      // The short seek can complete on the consumer before the server flush
      // callback is scheduled. Also exercise ordered delivery of long ranges.
      final full = await (await c.getUrl(relay.videoUri)).close();
      var n = 0;
      await for (final chunk in full) {
        for (final b in chunk) {
          check(b == media[n++], 'bad ordered bytes');
        }
      }
      check(
        n == media.length && routes == 1,
        'no video delivered on the route',
      );
    } finally {
      await relay.close();
    }
    var failed = 0;
    final deny = await BtrVodRelay.startFixture(
      video: [base.replace(path: '/deny')],
      onReadFailure: () => failed++,
    );
    final before = upstream;
    try {
      for (var i = 0; i < 2; i++) {
        final res = await (await c.getUrl(deny.videoUri)).close();
        await res.drain<void>();
        check(res.statusCode >= 400, 'denial accepted');
      }
      check(
        deny.accessDenied && upstream == before + 1 && failed == 0,
        'retried service denial',
      );
    } finally {
      await deny.close();
    }
    final redir = await BtrVodRelay.startFixture(
      video: [base.replace(path: '/redirect')],
      onReadFailure: () => failed++,
    );
    try {
      final res = await (await c.getUrl(redir.videoUri)).close();
      await res.drain<void>();
      check(
        res.statusCode >= 400 && quarantined == 0 && failed == 1,
        'redirect escaped policy',
      );
    } finally {
      await redir.close();
    }
    print(
      'PASS: allowed targets, token path, Host and method, exact suffix, verified route, denial, redirect, cleanup',
    );
  } finally {
    c.close(force: true);
    await server.close(force: true);
  }
}
