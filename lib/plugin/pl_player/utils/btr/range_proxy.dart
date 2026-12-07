// Native download-layer adaptation of Bilibili-thread-ripper (MIT).
// The existing media_kit player continues to demux, decode, seek and render.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'auto_concurrency.dart';
import 'cdn_resolver.dart';
import 'track_health.dart';

class RipperRangeProxy {
  RipperRangeProxy({
    int concurrency = 8,
    this.fixture = false,
    this.onReadFailure,
    this.health,
    this.onActiveRoutes,
    this.autoConcurrency,
    required this.userAgent,
    this.referer = 'https://www.bilibili.com/',
    this.onActiveRequestsChanged,
  }) : _fixedConcurrency = concurrency,
       assert(concurrency > 0 && concurrency <= 128);

  final void Function(int active)? onActiveRequestsChanged;
  final int _fixedConcurrency;
  final RipperAutoConcurrency? autoConcurrency;
  int get concurrency => autoConcurrency?.threads ?? _fixedConcurrency;
  final bool fixture;
  final BtrTrackHealth? health;
  final void Function()? onReadFailure;
  final void Function(int)? onActiveRoutes;
  final _usedRoutes = <String>{};
  void _delivered(_Track track, Uri url) {
    if (!track.isAudio && _usedRoutes.add(url.authority)) {
      onActiveRoutes?.call(_usedRoutes.length);
    }
  }

  bool _denied = false;
  bool get accessDenied => _denied;
  bool _notified = false;
  void _failed() {
    if (!_closed && !_notified) {
      _notified = true;
      onReadFailure?.call();
    }
  }

  static bool trusted(Uri u) =>
      u.scheme == 'https' &&
      u.port == 443 &&
      !u.hasFragment &&
      u.userInfo.isEmpty &&
      (u.host.endsWith('.bilivideo.com') ||
          u.host.endsWith('.bilivideo.cn') ||
          u.host.endsWith('.bilivideo.net') ||
          u.host == 'upos-hz-mirrorakam.akamaized.net');
  bool _allowed(Uri u) => fixture
      ? u.scheme == 'http' &&
            u.host == '127.0.0.1' &&
            u.userInfo.isEmpty &&
            !u.hasFragment
      : trusted(u);
  final _assignments = RipperAssignments();
  double _connectionBps = 0;
  double _pieceMs = 0;
  // How long a request on this route waits for its response head.
  double _headMs = 0;
  int get _hedgeMs =>
      _pieceMs == 0 ? 900 : (_pieceMs * 1.5).round().clamp(250, 900);

  // Upstream hedgeDue without a playback deadline. The fixed delay alone
  // copied nearly every piece once the link itself was the limit, as each took
  // longer than 900 ms; the copies took a third of the bandwidth and playback
  // stalled. A copy now starts for a first copy that is stopped, slower than
  // this route's connections, or slower than the copy's node; a copy beside
  // one on pace only takes bandwidth from the pieces behind it.
  bool _hedgeDue(_Receiving first, int delayMs, double copyBps) {
    final ran = first.clock?.elapsedMilliseconds;
    if (ran == null || ran < delayMs) return false;
    // A node not measured yet is tried, as the chance of a faster one.
    if (copyBps == 0 || _connectionBps == 0) return true;
    // No body yet: heads queue behind the other transfers on a busy link.
    if (first.received == 0) return ran >= _headMs * 1.5;
    if (ran - first.lastAt >= delayMs) return true;
    // Judge the pace over a whole delay of transfer, not the wait for it.
    final moving = ran - first.firstAt;
    if (moving < delayMs) return false;
    final rate = first.received * 1000 / moving;
    return copyBps > rate * 1.5 || rate < _connectionBps * .6;
  }

  void _measure(int bytes, Duration elapsed) {
    if (bytes < 48 * 1024 || elapsed.inMicroseconds <= 0) return;
    final ms = elapsed.inMicroseconds / 1000;
    final bps = bytes * 1000 / ms;
    _connectionBps = _connectionBps == 0 ? bps : _connectionBps * .7 + bps * .3;
    _pieceMs = _pieceMs == 0 ? ms : _pieceMs * .7 + ms * .3;
  }

  int _minChunk(int length, int budget, int hosts) {
    if (_connectionBps == 0) return 64 * 1024;
    final target = (_connectionBps * .6 / (64 * 1024)).floor() * 64 * 1024;
    final spread = (length / max(1, min(max(4, hosts), budget))).ceil();
    return max(64 * 1024, min(1024 * 1024, min(target, spread)));
  }

  final String userAgent;
  final String referer;
  final _tracks = <String, _Track>{};
  final _bans = RipperBanList();
  final _jobs = <_Job>{};
  final _client = HttpClient()
    ..badCertificateCallback = null
    ..autoUncompress = false
    ..connectionTimeout = const Duration(milliseconds: 5500);
  final _waiters = <_Waiter>[];
  int _sequence = 0;
  int _active = 0;
  int _normalActive = 0;
  int get _normalLimit => concurrency == 1
      ? 1
      : concurrency -
            max(1, (concurrency / 8).ceil()).clamp(1, concurrency - 1);
  bool _closed = false;
  HttpServer? _server;
  final String _token = List.generate(
    24,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<void> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('Download session closed');
    }
    _server = server;
    autoConcurrency?.newSession();
    autoConcurrency?.onChanged = _drain;
    // Transport disconnects can also fail response.close(); each request owns
    // its cleanup in finally, so never leak those errors to the app's zone.
    server.listen((request) => _serve(request).ignore());
  }

  // Explicit candidates are used by the loopback regression fixtures.
  String registerCandidates(
    List<Uri> urls, {
    List<Uri>? originals,
    bool isAudio = false,
  }) {
    if (_closed ||
        _server == null ||
        urls.isEmpty ||
        urls.any((u) => !_allowed(u)) ||
        (originals?.any((u) => !_allowed(u)) ?? false)) {
      throw StateError('No download session or media candidates');
    }
    final id = '/$_token/${_tracks.length}';
    _tracks[id] = _Track(
      RipperCdnResolver(
        urls.toList(),
        bans: _bans,
        overseas: true,
        originals: (originals ?? urls).toList(),
      ),
      isAudio,
    );
    return 'http://127.0.0.1:${_server!.port}$id';
  }

  void close() {
    if (_closed) return;
    _closed = true;
    autoConcurrency?.onChanged = null;
    autoConcurrency?.demand(0, concurrency, 0);
    for (final job in _jobs.toList()) {
      job.cancel();
    }
    _client.close(force: true);
    unawaited(_server?.close(force: true));
    for (final waiter in _waiters) {
      if (!waiter.ready.isCompleted) {
        waiter.ready.completeError(const HttpException('Session closed'));
      }
    }
    _waiters.clear();
    _tracks.clear();
  }

  Future<void> _slot(
    _Job job, {
    required bool rescue,
    required int priority,
  }) async {
    job.check();
    if (_closed) throw const HttpException('Download session closed');
    final waiter = _Waiter(rescue, priority, _sequence++);
    void cancel() {
      if (_waiters.remove(waiter)) {
        waiter.ready.completeError(const HttpException('Download cancelled'));
      }
    }

    job._listeners.add(cancel);
    _waiters.add(waiter);
    _drain();
    try {
      await waiter.ready.future;
    } finally {
      job._listeners.remove(cancel);
    }
  }

  void _drain() {
    if (_closed) return;
    _waiters.sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      return priority != 0 ? priority : a.sequence.compareTo(b.sequence);
    });
    while (_active < concurrency) {
      final index = _waiters.indexWhere(
        (w) => w.rescue || _normalActive < _normalLimit,
      );
      if (index < 0) break;
      final waiter = _waiters.removeAt(index);
      _active++;
      onActiveRequestsChanged?.call(_active);
      if (!waiter.rescue) _normalActive++;
      waiter.ready.complete();
    }
    autoConcurrency?.demand(_active, concurrency, _waiters.length);
  }

  void _release({required bool rescue}) {
    _active--;
    onActiveRequestsChanged?.call(_active);
    if (!rescue) _normalActive--;
    _drain();
  }

  void _checkAccess() {
    if (_denied) throw const _Refused();
  }

  Future<(HttpClientRequest, HttpClientResponse)> _get(
    Uri target,
    int start,
    int end,
    _Job job,
  ) async {
    var url = target;
    for (var hop = 0; hop <= 2; ++hop) {
      job.check();
      _checkAccess();
      if (!_allowed(url)) throw const HttpException('Untrusted media hop');
      final request = await _client.getUrl(url);
      job.requests.add(request);
      try {
        job.check();
        _checkAccess();
        request.followRedirects = false;
        request.headers
          ..set(HttpHeaders.rangeHeader, 'bytes=$start-$end')
          ..set(HttpHeaders.acceptEncodingHeader, 'identity')
          ..set(HttpHeaders.userAgentHeader, userAgent)
          ..set(HttpHeaders.refererHeader, referer);
        final response = await request.close().timeout(
          const Duration(milliseconds: 5500),
        );
        if (const {401, 403, 412, 429}.contains(response.statusCode)) {
          _denied = true;
          _client.close(force: true);
          throw const _Refused();
        }
        _checkAccess();
        if (!const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
          return (request, response);
        }
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null || hop == 2)
          throw const HttpException('Media redirect refused');
        url = url.resolve(location);
        await response.listen((_) {}).cancel();
        request.abort();
        job.requests.remove(request);
      } catch (_) {
        request.abort();
        job.requests.remove(request);
        rethrow;
      }
    }
    throw const HttpException('Media redirect refused');
  }

  static String? _strongTag(HttpHeaders headers) {
    final tag = headers.value(HttpHeaders.etagHeader);
    return tag != null && RegExp(r'^"[^"\r\n]*"$').hasMatch(tag) ? tag : null;
  }

  static String? _version(HttpHeaders headers) {
    final etag = _strongTag(headers);
    if (etag != null) return etag;
    final lm = headers.value(HttpHeaders.lastModifiedHeader);
    final date = headers.value(HttpHeaders.dateHeader);
    if (lm != null && date != null) {
      try {
        if (HttpDate.parse(date).difference(HttpDate.parse(lm)).inSeconds >= 60)
          return lm;
      } on Exception {
        /* not a strong validator */
      }
    }
    return null;
  }

  static bool _identityEncoding(HttpClientResponse r) {
    final encoding = r.headers.value(HttpHeaders.contentEncodingHeader);
    return encoding == null || encoding.toLowerCase() == 'identity';
  }

  Future<_Piece> _attempt(
    _Track track,
    Uri url,
    int start,
    int end,
    _Job job, {
    required bool rescue,
    required int priority,
    bool clip = false,
    _Resume? resume,
    _Receiving? receiving,
    _Receiving? primary,
    bool Function()? stillBlocked,
  }) async {
    await _slot(job, rescue: rescue, priority: priority);
    HttpClientRequest? request;
    final clock = Stopwatch()..start();
    receiving?.clock = clock;
    Timer? deadline;
    int status = 0;
    int received = 0;
    bool completed = false;
    try {
      job.check();
      _checkAccess();
      // A speculative continuation may have queued for a connection while
      // the original already started flowing again. This is not a CDN error.
      if (stillBlocked != null && !stillBlocked()) throw const _TailNotNeeded();
      if (track.bad.contains(url)) throw const _WrongRepresentation();
      // Take a snapshot only after obtaining a slot: the primary may have made
      // progress while its backup waited in the queue.
      if (receiving != null && resume != null) {
        resume.keep(primary?.snapshot());
        final prefix = resume.prefix;
        if (prefix != null &&
            prefix.length >= 32 * 1024 &&
            prefix.length < end - start + 1) {
          receiving.base = prefix;
          start += prefix.length;
        }
      }
      // Like upstream, one first-byte timeout covers connecting and the
      // response head together.
      final (r, response) = await _get(url, start, end, job);
      request = r;
      job.check();
      deadline = Timer(const Duration(seconds: 15), () {
        request?.abort(const HttpException('Range attempt timed out'));
      });
      final headMs = clock.elapsedMicroseconds / 1000;
      _headMs = _headMs == 0 ? headMs : _headMs * .7 + headMs * .3;
      status = response.statusCode;
      final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(
        response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
      );
      if (clip && match != null) {
        // A probe may reach past the end of a file shorter than itself; the
        // CDN then sends the bytes that exist.
        final last = int.parse(match[3]!) - 1;
        if (int.parse(match[2]!) == last && last < end) end = last;
      }
      if (response.statusCode != 206 ||
          !_identityEncoding(response) ||
          (response.contentLength >= 0 &&
              response.contentLength != end - start + 1) ||
          match == null ||
          int.parse(match[1]!) != start ||
          int.parse(match[2]!) != end) {
        throw const HttpException('Invalid CDN Range response');
      }
      final total = int.parse(match[3]!);
      final version = _version(response.headers);
      final anchor = track.anchor;
      if (anchor != null &&
          url != anchor.url &&
          (anchor.version == null ||
              !anchor.version!.startsWith('"') ||
              _strongTag(response.headers) != anchor.version)) {
        throw const _WrongRepresentation();
      }
      if (track.versions.containsKey(url) && track.versions[url] != version) {
        throw const _WrongRepresentation();
      }
      if (total <= end || (track.total != null && total != track.total)) {
        throw const HttpException('Inconsistent CDN resource length');
      }
      // Establish resource identity before retaining a partial response.
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 4))) {
        job.check();
        _checkAccess();
        received += chunk.length;
        autoConcurrency?.activity();
        bytes.add(chunk);
        if (bytes.length > end - start + 1) {
          receiving?.chunks.clear();
          throw const HttpException('Oversized CDN Range body');
        }
        receiving?.add(chunk, clock.elapsedMilliseconds);
      }
      if (bytes.length != end - start + 1) {
        throw const HttpException('Truncated CDN Range body');
      }
      completed = true;
      _measure(received, clock.elapsed);
      track.resolver.success(url, bytes.length, clock.elapsed);
      final result = BytesBuilder(copy: false);
      if (receiving?.base case final base?) result.add(base);
      result.add(bytes.takeBytes());
      return _Piece(result.takeBytes(), total, url, version);
    } catch (error) {
      if (error is _TailNotNeeded) rethrow;
      if (error is _WrongRepresentation) {
        track.bad.add(url);
        // Ineligible mirrors cannot take new slots even if a ban expires.
        track.resolver.urls.remove(url);
        track.resolver.originals.remove(url);
      }
      if (receiving != null) resume?.keep(receiving.snapshot());
      if (!job.cancelled) {
        track.resolver.failure(url, status: status, received: received);
        if (status == 412 || status == 429) {
          autoConcurrency?.pushback();
        } else if (received == 0 && error is TimeoutException) {
          autoConcurrency?.slow();
        }
      } else if (received >= 48 * 1024) {
        track.resolver.sample(
          url,
          received * 1000000 / max(1, clock.elapsedMicroseconds),
        );
      }
      rethrow;
    } finally {
      deadline?.cancel();
      if (!completed) request?.abort();
      job.requests.remove(request);
      _release(rescue: rescue);
    }
  }

  // Equivalent to startupAttempt / downloadPiece's Promise.any: stagger
  // metadata at 0/120/300 ms, race startup heads immediately, and hedge media.
  Future<_Piece> _race(
    _Track track,
    List<Uri> urls,
    int start,
    int end,
    _Job parent, {
    required int priority,
    bool metadata = false,
    bool startup = false,
    bool hurry = false,
    _Resume? resume,
    _Feed? feed,
  }) async {
    // A track can have just one usable origin even when the other track has
    // mirrors. A verified later range on this origin can finish while the
    // connection carrying the next playable bytes is stuck.
    final sameOriginTail =
        urls.length == 1 &&
        feed != null &&
        !feed.usedTail &&
        track.anchor?.version?.startsWith('"') == true;
    if (sameOriginTail) urls = [urls.single, urls.single];
    final result = Completer<_Piece>();
    final jobs = <_Job>[];
    final timers = <Timer>[];
    final launched = <int>{};
    final receiving = urls.map(_Receiving.new).toList();
    if (feed != null) receiving.forEach(feed.add);
    Timer? tailTimer;
    int idleLeft() =>
        max(750, _hedgeMs) -
        (receiving.first.clock!.elapsedMilliseconds - receiving.first.lastAt);
    int failures = 0;
    void launch(int index) {
      if (result.isCompleted || parent.cancelled || !launched.add(index)) {
        return;
      }
      final job = _Job();
      jobs.add(job);
      parent.children.add(job);
      _attempt(
        track,
        urls[index],
        start,
        end,
        job,
        rescue: index > 0,
        priority: priority + (index > 0 && !metadata ? 20 : 0),
        clip: metadata,
        resume: resume,
        receiving: metadata ? null : receiving[index],
        primary: index > 0 ? receiving.first : null,
        stillBlocked: sameOriginTail && index > 0
            ? () => idleLeft() <= 0
            : null,
      ).then(
        (piece) {
          if (!result.isCompleted) result.complete(piece);
        },
        onError: (Object error, StackTrace stack) {
          if (_denied && !result.isCompleted) {
            result.completeError(const _Refused(), stack);
            return;
          }
          failures++;
          if (sameOriginTail && index == 0 && !launched.contains(1)) {
            // Hard failures use the regular retry/refusal path. The extra
            // connection is strictly for a live but blocked ordered prefix.
            if (!result.isCompleted) result.completeError(error, stack);
            return;
          }
          if (index == 0 && urls.length > 1 && !metadata) launch(1);
          if (failures == urls.length && !result.isCompleted) {
            result.completeError(error, stack);
          }
        },
      );
    }

    launch(0);
    for (var i = 1; i < urls.length; i++) {
      if (sameOriginTail) {
        void checkTail() {
          if (tailTimer != null ||
              result.isCompleted ||
              parent.cancelled ||
              feed.usedTail ||
              !feed.front ||
              !feed.hasLaterCompletion(urls.first) ||
              receiving.first.received < 32 * 1024 ||
              !track.resolver.bans.allows(urls.first)) {
            return;
          }
          final left = idleLeft();
          if (left <= 0) {
            feed.usedTail = true;
            launch(i);
          } else {
            tailTimer = Timer(Duration(milliseconds: left), () {
              tailTimer = null;
              checkTail();
            });
          }
        }

        feed.checkTail = checkTail;
        checkTail();
        continue;
      }
      final delay = metadata
          ? (i == 1 ? 120 : 300)
          : startup
          ? 0
          : hurry
          ? min(250, _hedgeMs)
          : _hedgeMs;
      if (delay == 0) {
        launch(i);
      } else if (metadata) {
        timers.add(Timer(Duration(milliseconds: delay), () => launch(i)));
      } else {
        // Checked every 50 ms like upstream, from the first check due.
        void check() {
          if (result.isCompleted || parent.cancelled) return;
          if (_hedgeDue(
            receiving.first,
            delay,
            track.resolver.speed(urls[i]),
          )) {
            launch(i);
          } else {
            timers.add(Timer(const Duration(milliseconds: 50), check));
          }
        }

        timers.add(Timer(Duration(milliseconds: delay), check));
      }
    }
    try {
      return await parent.race(result.future);
    } finally {
      tailTimer?.cancel();
      if (sameOriginTail) feed.checkTail = null;
      for (final timer in timers) {
        timer.cancel();
      }
      for (final job in jobs) {
        job.cancel();
        parent.children.remove(job);
      }
    }
  }

  Future<_Piece> _download(
    _Track track,
    int start,
    int end,
    _Job job, {
    List<Uri> preferred = const [],
    int pieceIndex = 0,
    int priority = 50,
    bool metadata = false,
    bool startup = false,
    bool hurry = false,
    _Feed? feed,
  }) async {
    final clock = Stopwatch()..start();
    final resume = _Resume(end - start + 1);
    Object error = const HttpException('No available CDN');
    for (var round = 0; round < 3; round++) {
      job.check();
      _checkAccess();
      if (round > 0) {
        if (clock.elapsed > const Duration(seconds: 25)) break;
        await job.race(
          Future<void>.delayed(
            Duration(milliseconds: 500 * (1 << (round - 1))),
          ),
        );
      }
      if (metadata) {
        var urls = track.resolver.startupCandidates().take(3).toList();
        if (urls.isEmpty && round > 0) {
          urls = track.resolver.ordered(round).take(3).toList();
        }
        if (urls.isEmpty) break;
        try {
          return await _race(
            track,
            urls,
            start,
            end,
            job,
            priority: 220,
            metadata: true,
          );
        } catch (e) {
          error = e;
        }
        continue;
      }
      final candidates = track.resolver.pieceCandidates(
        preferred,
        pieceIndex,
        round,
      );
      final limit = min(8, candidates.length);
      final tried = <Uri>{};
      while (tried.length < limit) {
        job.check();
        _checkAccess();
        final untried = candidates.where((u) => !tried.contains(u)).toList();
        final allowed = untried.where(track.resolver.bans.allows).toList();
        final pair = (allowed.isEmpty ? untried : allowed)
            .take(min(startup ? limit : 2, limit - tried.length))
            .toList();
        if (pair.isEmpty) break;
        tried.addAll(pair);
        try {
          final piece = await _race(
            track,
            pair,
            start,
            end,
            job,
            priority: priority,
            startup: startup,
            hurry: hurry,
            resume: resume,
            feed: feed,
          );
          job.check();
          autoConcurrency?.delivered(piece.bytes.length);
          return piece;
        } catch (e) {
          error = e;
        }
      }
    }
    job.check();
    throw error;
  }

  Future<void> _serve(HttpRequest request) async {
    final track = _tracks[request.uri.path];
    if (track == null ||
        _closed ||
        request.uri.hasQuery ||
        request.uri.hasScheme ||
        request.uri.hasAuthority ||
        request.uri.hasFragment ||
        request.connectionInfo?.remoteAddress.isLoopback != true ||
        request.headers.value(HttpHeaders.hostHeader) !=
            '127.0.0.1:${_server!.port}') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      await request.response.close();
      return;
    }
    if (_denied || _jobs.length >= 4) {
      request.response.statusCode = _denied
          ? HttpStatus.forbidden
          : HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    final ranges = request.headers[HttpHeaders.rangeHeader];
    if (ranges != null &&
        (ranges.length != 1 ||
            !RegExp(r'^bytes=(?:\d{1,18}-\d{0,18}|-\d{1,18})$')
                .hasMatch(ranges.single))) {
      request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await request.response.close();
      return;
    }
    // dart:io never tells a handler that its client went away: writes to the
    // dead connection are dropped or flush() never returns, and response.done
    // only completes on close(). Own the socket instead, so that mpv closing
    // it (a seek, a demuxer reopen) ends this request's downloads at once.
    final Socket socket;
    try {
      socket = await request.response.detachSocket(writeHeaders: false);
    } catch (_) {
      return;
    }
    final job = _Job();
    _jobs.add(job);
    job._listeners.add(socket.destroy);
    if (request.method == 'GET') {
      // mpv reads a track over one connection. Its next request (a seek or a
      // reopen) arrives before it closes the old one; stop the old one now.
      track.request?.cancel();
      track.request = job;
      health?.begin(track.isAudio, job);
      // mpv only asks again for bytes its cache lacks, i.e. upstream's seek
      // outside the buffer.
      if (track.opened) autoConcurrency?.newSession();
      track.opened = true;
    }
    socket.listen(
      null,
      onError: (Object _) => job.cancel(),
      onDone: job.cancel,
      cancelOnError: true,
    );
    unawaited(socket.done.then((_) {}, onError: (Object _) => job.cancel()));
    void writeHead(int status, int length, [String? contentRange]) {
      socket.add(
        ascii.encode(
          'HTTP/1.1 $status ${_reasons[status]}\r\n'
          'Content-Type: application/octet-stream\r\n'
          'Accept-Ranges: bytes\r\n'
          'Content-Length: $length\r\n'
          '${contentRange == null ? '' : 'Content-Range: $contentRange\r\n'}'
          'Connection: close\r\n'
          '\r\n',
        ),
      );
    }

    bool sentHeaders = false;
    try {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      _Piece? probe;
      if (track.anchor == null) {
        // mpv opens a track from byte 0. The probe then fetches the first
        // 64 KiB and doubles as the head, saving a round trip.
        probe = await _download(
          track,
          0,
          64 * 1024 - 1,
          job,
          metadata: true,
        );
        if (track.anchor == null) {
          track.anchor = probe;
          track.total = probe.total;
          track.versions[probe.url] = probe.version;
        } else {
          // Another HEAD/GET won the metadata race; do not emit a second anchor.
          probe = track.anchor;
        }
      }
      final total = track.total!;
      final (start, end) = parseRange(range, total);
      final status = range == null ? HttpStatus.ok : HttpStatus.partialContent;
      final contentRange = range == null ? null : 'bytes $start-$end/$total';
      if (request.method == 'HEAD') {
        writeHead(status, end - start + 1, contentRange);
        sentHeaders = true;
      } else {
        // A bounded window prevents mpv's open-ended ranges from buffering an
        // entire movie in memory. Flush in file order with socket backpressure.
        // Sliding bounded window: refill after each emitted piece, without
        // waiting for the slowest member of a batch. Larger steady-state
        // pieces amortize overseas request latency; keep the first one small.
        final headEnd = min(end, start + 64 * 1024 - 1);
        final head = probe != null && start == 0 && probe.bytes.length > headEnd
            ? _Piece(
                Uint8List.sublistView(probe.bytes, 0, headEnd + 1),
                total,
                probe.url,
              )
            : await _download(
                track,
                start,
                headEnd,
                job,
                preferred: track.resolver.rangeCandidates(),
                startup: true,
                priority: 220,
              );
        job.check();
        health?.waiting(track.isAudio, job, false);
        writeHead(status, end - start + 1, contentRange);
        socket.add(head.bytes);
        sentHeaders = true;
        await job.race(socket.flush());
        health?.flushed(track.isAudio, job, head.bytes.length);
        _delivered(track, head.url);
        var cursor = headEnd + 1;
        var index = 1;
        int pieceBudget() {
          final audioBudget = max(
            1,
            min(_normalLimit, (concurrency / 8).ceil()),
          );
          // Keep two audio pieces in flight so that one request's round trip
          // overlaps the other's transfer; video keeps its share.
          return track.isAudio
              ? max(2, audioBudget)
              : max(1, _normalLimit - audioBudget);
        }

        var budget = pieceBudget();
        var preferred = <Uri>[head.url];
        var primaries = <Uri>[];
        var batchIndex = 0;
        var size = 64 * 1024;
        var written = headEnd + 1;
        final furthestComplete = <Uri, int>{};
        final pieces = <(_Feed, Future<(_Piece?, Object?, StackTrace?)>)>[];
        void enqueue() {
          if (cursor > end) return;
          if (batchIndex >= primaries.length) {
            final startupBatch = index <= budget;
            preferred = track.resolver.rangeCandidates();
            final proven = startupBatch
                ? preferred
                      .where(
                        (url) =>
                            url == head.url || track.resolver.speed(url) > 0,
                      )
                      .toList()
                : preferred;
            if (proven.isEmpty) proven.add(head.url);
            // One 64 KiB audio piece per round trip capped audio near
            // 1 Mbit/s on high-latency routes. Pieces of at least 256 KiB,
            // larger on fast connections (up to 1 MiB), amortize it.
            final window = min(
              end - cursor + 1,
              track.isAudio
                  ? budget *
                        max<int>(
                          256 * 1024,
                          _minChunk(end - cursor + 1, budget, preferred.length),
                        )
                  : 2 * 1024 * 1024 - 64 * 1024,
            );
            final floor = _minChunk(window, budget, preferred.length);
            final count = min(budget, max(1, (window / floor).ceil()));
            size = (window / count).ceil();
            primaries = _assignments.assign(proven, track.resolver, count);
            batchIndex = 0;
          }
          // Native mpv requests are open-ended rather than SIDX segments.
          // Partition a bounded 2 MiB video window over the same piece budget
          // instead of turning the upstream 64 KiB minimum into a fixed size.
          final last = min(end, cursor + size - 1);
          final primary = primaries[batchIndex++];
          final startOfPiece = cursor;
          final feed = _Feed(
            cursor,
            (url) => (furthestComplete[url] ?? -1) > startOfPiece,
          );
          final result =
              _download(
                track,
                cursor,
                last,
                job,
                preferred: [
                  primary,
                  ...preferred.where((url) => url != primary),
                ],
                pieceIndex: index,
                hurry: index <= budget,
                priority: index <= budget
                    ? 120 - min(30, index++)
                    : 55 - min(20, index++ % budget),
                feed: feed,
              ).then<(_Piece?, Object?, StackTrace?)>(
                (piece) {
                  furthestComplete.update(
                    piece.url,
                    (previous) => max(previous, startOfPiece),
                    ifAbsent: () => startOfPiece,
                  );
                  if (pieces.isNotEmpty) pieces.first.$1.checkTail?.call();
                  return (piece, null, null);
                },
                onError: (Object error, StackTrace stack) =>
                    (null, error, stack),
              );
          pieces.add((feed, result.whenComplete(feed.finish)));
          cursor = last + 1;
        }

        for (var i = 0; i < budget; i++) {
          enqueue();
        }
        while (pieces.isNotEmpty) {
          final (feed, result) = pieces.first;
          feed.front = true;
          feed.checkTail?.call();
          final emitted = <Uri>{};
          // Pass on the next piece's bytes as they arrive. Waiting for whole
          // pieces that share a slow link with the rest in flight starved
          // playback, audio first: its 64 KiB head lasts about two seconds.
          while (!feed.done) {
            if (feed.from(written) case (final source, final bytes)) {
              health?.waiting(track.isAudio, job, false);
              socket.add(bytes);
              written += bytes.length;
              await job.race(socket.flush());
              health?.flushed(track.isAudio, job, bytes.length);
              emitted.add(source);
            } else {
              health?.waiting(track.isAudio, job, true);
              await job.race(feed.changed);
            }
            job.check();
          }
          pieces.removeAt(0);
          final (piece, error, stack) = await result;
          health?.waiting(track.isAudio, job, false);
          if (error != null) Error.throwWithStackTrace(error, stack!);
          job.check();
          if (piece!.total != total) {
            throw const HttpException('Resource changed');
          }
          final tailBytes = feed.start + piece.bytes.length - written;
          if (tailBytes > 0) {
            socket.add(
              Uint8List.sublistView(piece.bytes, written - feed.start),
            );
            written = feed.start + piece.bytes.length;
            emitted.add(piece.url);
          }
          await job.race(socket.flush());
          if (tailBytes > 0) health?.flushed(track.isAudio, job, tailBytes);
          if (emitted.contains(piece.url)) _delivered(track, piece.url);
          job.check();
          budget = pieceBudget();
          while (pieces.length < budget && cursor <= end) {
            enqueue();
          }
        }
      }
      await job.race(socket.close());
    } on FormatException {
      try {
        writeHead(
          HttpStatus.requestedRangeNotSatisfiable,
          0,
          'bytes */${track.total}',
        );
        await job.race(socket.close());
      } catch (_) {}
    } catch (_) {
      // After the headers, the reset in finally makes a truncated byte stream
      // visible to mpv instead of pretending it completed.
      if (!_denied && !job.cancelled && request.method == 'GET') _failed();
      if (!sentHeaders) {
        try {
          writeHead(HttpStatus.badGateway, 0);
          await job.race(socket.close());
        } catch (_) {}
      }
    } finally {
      health?.end(track.isAudio, job);
      job.cancel();
      _jobs.remove(job);
      if (identical(track.request, job)) track.request = null;
    }
  }

  static const _reasons = {
    HttpStatus.ok: 'OK',
    HttpStatus.partialContent: 'Partial Content',
    HttpStatus.requestedRangeNotSatisfiable: 'Range Not Satisfiable',
    HttpStatus.badGateway: 'Bad Gateway',
  };

  static (int, int) parseRange(String? value, int total) {
    if (value == null) return (0, total - 1);
    final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(value);
    if (match == null || (match[1]!.isEmpty && match[2]!.isEmpty)) {
      throw const FormatException('Invalid Range');
    }
    final int start;
    final int end;
    if (match[1]!.isEmpty) {
      final suffix = int.parse(match[2]!);
      if (suffix <= 0) throw const FormatException('Invalid suffix');
      start = max(0, total - suffix);
      end = total - 1;
    } else {
      start = int.parse(match[1]!);
      end = match[2]!.isEmpty
          ? total - 1
          : min(int.parse(match[2]!), total - 1);
    }
    if (start >= total || end < start) {
      throw const FormatException('Unsatisfiable Range');
    }
    return (start, end);
  }
}

class _Track {
  _Track(this.resolver, this.isAudio);
  final bool isAudio;
  final RipperCdnResolver resolver;
  int? total;
  _Piece? anchor;
  final versions = <Uri, String?>{};
  final bad = <Uri>{};
  _Job? request;
  bool opened = false;
}

class _Piece {
  _Piece(this.bytes, this.total, this.url, [this.version]);
  final Uri url;
  final Uint8List bytes;
  final int total;
  final String? version;
}

final class _Refused implements Exception {
  const _Refused();
}

final class _TailNotNeeded implements Exception {
  const _TailNotNeeded();
}

final class _WrongRepresentation implements Exception {
  const _WrongRepresentation();
}

class _Resume {
  _Resume(this.length);
  final int length;
  Uint8List? prefix;

  void keep(Uint8List? bytes) {
    if (bytes != null &&
        bytes.length > (prefix?.length ?? 0) &&
        bytes.length < length) {
      prefix = bytes;
    }
  }
}

class _Receiving {
  _Receiving(this.source);
  final Uri source;
  Uint8List? base;
  final chunks = <List<int>>[];
  void Function()? onData;
  // From the moment this copy held a connection: when its first and latest
  // bytes arrived, and how many it received itself (the base excluded).
  Stopwatch? clock;
  int firstAt = 0;
  int lastAt = 0;
  int received = 0;

  void add(List<int> chunk, int at) {
    if (received == 0) firstAt = at;
    lastAt = at;
    received += chunk.length;
    chunks.add(chunk);
    onData?.call();
  }

  int get length => chunks.fold(base?.length ?? 0, (n, c) => n + c.length);
  Uint8List snapshot() {
    final bytes = BytesBuilder(copy: false);
    if (base != null) bytes.add(base!);
    for (final chunk in chunks) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  /// The received bytes from [offset] within the piece on.
  Uint8List from(int offset) {
    final bytes = BytesBuilder(copy: false);
    var at = 0;
    for (final part in [?base, ...chunks]) {
      final next = at + part.length;
      if (next > offset) {
        bytes.add(at >= offset ? part : part.sublist(offset - at));
      }
      at = next;
    }
    return bytes.takeBytes();
  }
}

/// A piece still downloading, readable up to its furthest replica. Every
/// replica holds a verified prefix of the same bytes.
class _Feed {
  _Feed(this.start, this.hasLaterCompletion);
  final int start;
  final bool Function(Uri) hasLaterCompletion;
  bool front = false;
  bool usedTail = false;
  void Function()? checkTail;
  final _replicas = <_Receiving>[];
  Completer<void>? _waiter;
  bool done = false;

  void add(_Receiving replica) {
    _replicas.add(replica);
    replica.onData = _wake;
  }

  void _wake() {
    _waiter?.complete();
    _waiter = null;
    checkTail?.call();
  }

  void finish() {
    done = true;
    _wake();
  }

  /// Completes when a replica receives more or the piece finishes.
  Future<void> get changed => (_waiter ??= Completer<void>()).future;

  /// Bytes from file offset [position] on, if any have arrived.
  (Uri, Uint8List)? from(int position) {
    final offset = position - start;
    _Receiving? best;
    var most = offset;
    for (final replica in _replicas) {
      final length = replica.length;
      if (length > most) {
        most = length;
        best = replica;
      }
    }
    return best == null ? null : (best.source, best.from(offset));
  }
}

class _Job {
  final requests = <HttpClientRequest>{};
  final children = <_Job>{};
  final _listeners = <void Function()>{};
  bool cancelled = false;

  Future<T> race<T>(Future<T> operation) async {
    final result = Completer<T>();
    void cancelWait() {
      if (!result.isCompleted) {
        result.completeError(const HttpException('Cancelled'));
      }
    }

    _listeners.add(cancelWait);
    operation.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      },
    );
    if (cancelled) cancelWait();
    try {
      return await result.future;
    } finally {
      _listeners.remove(cancelWait);
    }
  }

  void check() {
    if (cancelled) throw const HttpException('Download cancelled');
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    for (final listener in _listeners.toList()) {
      listener();
    }
    for (final request in requests) {
      request.abort();
    }
    for (final child in children) {
      child.cancel();
    }
  }
}

class _Waiter {
  _Waiter(this.rescue, this.priority, this.sequence);
  final bool rescue;
  final int priority;
  final int sequence;
  final ready = Completer<void>();
}
