import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

PlayUrlModel _playUrl(List<VideoQuality> videoIds) => PlayUrlModel.fromJson({
  'dash': {
    'duration': 0,
    'video': [
      for (final id in videoIds)
        {
          'id': id.code,
          'codecs': VideoDecodeFormatType.AV1.codes.first,
        },
    ],
  },
  'accept_quality': [
    for (final id in videoIds) id.code,
  ],
  'support_formats': [
    for (final id in videoIds)
      {
        'quality': id.code,
        'codecs': VideoDecodeFormatType.AV1.codes,
      },
  ],
});

VideoItem _track(
  String codecs, {
  VideoQuality quality = VideoQuality.super4K,
  String? url = 'https://video.example.test/segment.m4s',
  int width = 3840,
  int height = 2160,
  String fps = '60',
}) => VideoItem(
  id: quality.code,
  quality: quality,
  codecs: codecs,
  baseUrl: url,
  width: width,
  height: height,
  frameRate: fps,
);

void main() {
  group('4K playback codec selection', () {
    late Playback4kCodecPolicy policy;
    late VideoItem avc;

    setUp(() {
      policy = Playback4kCodecPolicy();
      avc = _track('avc1.640034');
    });

    for (final codecs in ['hev1.1.6.L153.B0', 'hvc1.1.6.L153.B0']) {
      test('selects the playable 4K $codecs track', () {
        final hevc = _track(codecs);
        expect(policy.select(avc, [avc, hevc], enabled: true), same(hevc));
      });
    }

    test('disabled selection keeps the original track', () {
      final hevc = _track('hev1');
      expect(policy.select(avc, [avc, hevc], enabled: false), same(avc));
    });

    test('a lower quality HEVC track does not replace 4K', () {
      final hevc = _track('hvc1', quality: VideoQuality.high108060);
      expect(policy.select(avc, [hevc, avc], enabled: true), same(avc));
    });

    test(
      'advertised HEVC without a media URL does not replace playable 4K',
      () {
        final missing = _track('hev1', url: null);
        final empty = _track('hvc1', url: '');
        expect(
          policy.select(avc, [missing, empty, avc], enabled: true),
          same(avc),
        );
      },
    );

    for (final quality in [
      VideoQuality.high108060,
      VideoQuality.hdr,
      VideoQuality.dolbyVision,
      VideoQuality.hdrVivid,
      VideoQuality.super8k,
    ]) {
      test('leaves the selected ${quality.desc} track alone', () {
        final original = _track('av01', quality: quality);
        final hevc = _track('hev1', quality: quality);
        expect(
          policy.select(original, [hevc, original], enabled: true),
          same(original),
        );
      });
    }

    test('4K60 is not exchanged for 4K30', () {
      final slower = _track('hvc1', fps: '30');
      expect(policy.select(avc, [slower, avc], enabled: true), same(avc));
    });

    test('a smaller image labelled 4K does not replace the original', () {
      final smaller = _track('hev1', width: 2560, height: 1440);
      expect(policy.select(avc, [smaller, avc], enabled: true), same(avc));
    });

    test('manual 4K AVC survives a refresh until the video is reset', () {
      final hevc = _track('hev1');
      policy.chooseManually(VideoDecodeFormatType.AVC);
      expect(policy.select(hevc, [hevc, avc], enabled: true), same(avc));

      // Reloading URLs supplies new track objects for the same video.
      final freshAvc = _track('avc1', url: 'https://new.example.test/avc.m4s');
      final freshHevc = _track(
        'hvc1',
        url: 'https://new.example.test/hevc.m4s',
      );
      final refreshed = [freshAvc, freshHevc];
      expect(
        policy.select(freshHevc, refreshed, enabled: true),
        same(freshAvc),
      );

      policy.reset();
      expect(
        policy.select(freshAvc, refreshed, enabled: true),
        same(freshHevc),
      );
    });
  });

  test('find target quality', () {
    final playUrl = _playUrl(VideoQuality.values);
    final dash = playUrl.dash!;
    final preferQa = VideoQuality.high1080.code;
    final (
      int targetQuality,
      FormatItem targetFormat,
      VideoDecodeFormatType targetDecode,
      VideoItem targetVideo,
    ) = VideoUtils.findTargetVideo(
      dash.video!,
      preferQa,
      playUrl.acceptQuality,
      playUrl.supportFormats!,
      [.AV1],
    );
    expect(targetQuality, preferQa);
  });

  test('find closest quality', () {
    final playUrl = _playUrl(
      VideoQuality.values.toList()..remove(VideoQuality.high1080plus),
    );
    final dash = playUrl.dash!;
    final preferQa = VideoQuality.high1080plus.code;
    final (
      int targetQuality,
      FormatItem targetFormat,
      VideoDecodeFormatType targetDecode,
      VideoItem targetVideo,
    ) = VideoUtils.findTargetVideo(
      dash.video!,
      preferQa,
      playUrl.acceptQuality,
      playUrl.supportFormats!,
      [.AV1],
    );
    expect(targetQuality, VideoQuality.superResolution.code);
  });

  test('find closest quality', () {
    final playUrl = _playUrl([
      VideoQuality.dolbyVision,
      VideoQuality.high1080,
      VideoQuality.clear480,
    ]);
    final dash = playUrl.dash!;
    final preferQa = VideoQuality.speed240.code;
    final (
      int targetQuality,
      FormatItem targetFormat,
      VideoDecodeFormatType targetDecode,
      VideoItem targetVideo,
    ) = VideoUtils.findTargetVideo(
      dash.video!,
      preferQa,
      playUrl.acceptQuality,
      playUrl.supportFormats!,
      [.AV1],
    );
    expect(targetQuality, VideoQuality.clear480.code);
  });
}
