import 'auto_concurrency.dart';
import 'range_proxy.dart';
import 'track_health.dart';

/// A revocable on-device download session for already-selected signed tracks.
/// Only exact API-supplied URLs accepted here can become upstream routes.
final class BtrVodRelay {
  BtrVodRelay._(this._proxy, this.videoUri, this.audioUri);
  final RipperRangeProxy _proxy;
  final Uri videoUri;
  final Uri? audioUri;
  bool get accessDenied => _proxy.accessDenied;
  BtrTrackHealth? get health => _proxy.health;
  int get threads => _proxy.concurrency;
  void updateBuffer(double aheadSeconds, {required bool playing}) {
    if (aheadSeconds.isFinite && aheadSeconds >= 0) {
      _proxy.autoConcurrency?.buffer(aheadSeconds, playing);
    }
  }

  void reportStall() => _proxy.autoConcurrency?.stall();
  Future<void> close() async => _proxy.close();

  static Future<BtrVodRelay> start({
    required List<Uri> video,
    List<Uri> audio = const [],
    required String userAgent,
    required bool cellular,
    int? videoBitsPerSecond,
    int? audioBitsPerSecond,
    bool measureTracks = false,
    void Function()? onReadFailure,
    void Function(int routes)? onActiveRoutes,
  }) => _start(
    video,
    audio,
    userAgent,
    cellular,
    false,
    videoBitsPerSecond,
    audioBitsPerSecond,
    measureTracks,
    onReadFailure,
    onActiveRoutes,
  );

  /// Isolated regression fixtures: only literal IPv4 loopback upstreams.
  static Future<BtrVodRelay> startFixture({
    required List<Uri> video,
    List<Uri> audio = const [],
    bool cellular = false,
    int? videoBitsPerSecond,
    int? audioBitsPerSecond,
    bool measureTracks = false,
    void Function()? onReadFailure,
    void Function(int routes)? onActiveRoutes,
  }) => _start(
    video,
    audio,
    'local-fixture',
    cellular,
    true,
    videoBitsPerSecond,
    audioBitsPerSecond,
    measureTracks,
    onReadFailure,
    onActiveRoutes,
  );

  static Future<BtrVodRelay> _start(
    List<Uri> video,
    List<Uri> audio,
    String agent,
    bool cellular,
    bool fixture,
    int? videoBitsPerSecond,
    int? audioBitsPerSecond,
    bool measureTracks,
    void Function()? onReadFailure,
    void Function(int)? onActiveRoutes,
  ) async {
    List<Uri> vetted(List<Uri> candidates) {
      final hosts = <String>{};
      return candidates
          .where(
            (u) =>
                (fixture
                    ? u.scheme == 'http' &&
                          u.host == '127.0.0.1' &&
                          u.userInfo.isEmpty &&
                          !u.hasFragment
                    : RipperRangeProxy.trusted(u)) &&
                hosts.add(u.authority),
          )
          .take(4)
          .toList(growable: false);
    }

    final v = vetted(video), a = vetted(audio);
    if (v.isEmpty || (audio.isNotEmpty && a.isEmpty)) {
      throw const FormatException('No trusted media source for chosen track');
    }
    final proxy = RipperRangeProxy(
      userAgent: agent,
      fixture: fixture,
      autoConcurrency: RipperAutoConcurrency(
        cellular: cellular,
        videoBitsPerSecond: videoBitsPerSecond,
        audioBitsPerSecond: audioBitsPerSecond,
      ),
      health: measureTracks ? (BtrTrackHealth()..sample()) : null,
      onReadFailure: onReadFailure,
      onActiveRoutes: onActiveRoutes,
    );
    try {
      await proxy.start();
      return BtrVodRelay._(
        proxy,
        Uri.parse(proxy.registerCandidates(v)),
        a.isEmpty
            ? null
            : Uri.parse(proxy.registerCandidates(a, isAudio: true)),
      );
    } catch (_) {
      proxy.close();
      rethrow;
    }
  }
}
