import 'package:PiliPlus/plugin/pl_player/utils/btr/btr_vod_relay.dart';
import 'package:PiliPlus/plugin/pl_player/utils/btr/range_proxy.dart';

/// No plan means the player uses its original media without creating a proxy.
final class ParallelVodPlan {
  const ParallelVodPlan._(
    this.video,
    this.audio,
    this.cellular,
    this.videoBps,
    this.audioBps,
  );
  final List<Uri> video, audio;
  final bool cellular;
  final int? videoBps, audioBps;

  static ParallelVodPlan? select({
    required bool enabled,
    required bool eligible,
    required String videoUrl,
    required String? audioUrl,
    required Iterable<String> videoCandidates,
    required Iterable<String> audioCandidates,
    required bool cellular,
    int? videoBps,
    int? audioBps,
  }) {
    if (!enabled || !eligible) return null;
    // Each iterable belongs to exactly one API-supplied representation.
    // A manually replaced host must never be treated as an equivalent source.
    List<Uri> exact(String selected, Iterable<String> candidates) {
      final main = Uri.tryParse(selected);
      if (main == null ||
          !RipperRangeProxy.trusted(main) ||
          !candidates.contains(selected)) {
        return const [];
      }
      final result = <Uri>{main};
      for (final item in candidates) {
        final uri = Uri.tryParse(item);
        if (uri != null && RipperRangeProxy.trusted(uri)) result.add(uri);
        if (result.length >= 6) break;
      }
      return List.unmodifiable(result);
    }

    final video = exact(videoUrl, videoCandidates);
    if (video.isEmpty) return null;
    final hasAudio = audioUrl != null && audioUrl.isNotEmpty;
    final audio = hasAudio ? exact(audioUrl, audioCandidates) : const <Uri>[];
    if (hasAudio && audio.isEmpty) return null;
    return ParallelVodPlan._(video, audio, cellular, videoBps, audioBps);
  }

  Future<BtrVodRelay> open(String userAgent, void Function() onReadFailure) =>
      BtrVodRelay.start(
        video: video,
        audio: audio,
        cellular: cellular,
        userAgent: userAgent,
        videoBitsPerSecond: videoBps,
        audioBitsPerSecond: audioBps,
        onReadFailure: onReadFailure,
      );
}
