import 'dart:math' as math;

/// Extra per-file mpv options, never a mutation of the user's cache settings.
/// mpv measures the threshold in media time (also after seeks/underruns).
Map<String, String> vodPrerollOptions(
  Map<String, String> buffer, {
  required bool androidCellular,
  required int? bitsPerSecond,
}) {
  if (!androidCellular || buffer['cache'] != 'yes') return const {};
  final seconds = double.tryParse(buffer['cache-secs'] ?? '');
  final bytes = int.tryParse(buffer['demuxer-max-bytes'] ?? '');
  if (seconds == null ||
      !seconds.isFinite ||
      seconds <= 0 ||
      bytes == null ||
      bytes <= 0) {
    return const {};
  }

  var wait = math.min(6.0, seconds);
  if (bitsPerSecond != null && bitsPerSecond > 0) {
    // Allow headroom for VBR bursts and demux packet overhead.
    wait = math.min(wait, bytes * 8.0 * 0.8 / bitsPerSecond);
  }
  // Never shorten mpv's usual 1s rebuffer target. If a stream does not
  // advertise bitrate, mpv itself resumes early on a full cache or EOF.
  if (wait <= 1) return const {};
  return {
    'cache-pause-initial': 'yes',
    'cache-pause-wait': ((wait * 1000).floor() / 1000).toStringAsFixed(3),
  };
}
