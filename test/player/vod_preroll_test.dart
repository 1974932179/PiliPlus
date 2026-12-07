import 'package:PiliPlus/plugin/pl_player/models/vod_preroll.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const settings = {
    'cache': 'yes',
    'cache-secs': '16.000',
    'demuxer-max-bytes': '4194304',
    'demuxer-max-back-bytes': '4194304',
  };
  Map<String, String> options({
    Map<String, String> base = settings,
    bool cellular = true,
    int? bps = 2000000,
  }) => vodPrerollOptions(base, androidCellular: cellular, bitsPerSecond: bps);

  test('six media seconds, no modification to cache settings or track', () {
    expect(options(), {
      'cache-pause-initial': 'yes',
      'cache-pause-wait': '6.000',
    });
    expect(options(base: {...settings, 'cache-secs': '32.000'}), options());
    expect(options(cellular: false), isEmpty);
    expect(options(base: {...settings, 'cache': 'no'}), isEmpty);
  });

  test('respect short time cap and high combined bitrate', () {
    expect(
      options(base: {...settings, 'cache-secs': '2.5'})['cache-pause-wait'],
      '2.500',
    );
    expect(options(bps: 16000000)['cache-pause-wait'], '1.677');
    expect(options(bps: 32000000), isEmpty);
  });

  test(
    'missing DASH bitrate still honors cache time and mpv byte/EOF stop',
    () {
      expect(options(bps: null)['cache-pause-wait'], '6.000');
      expect(
        options(
          base: {...settings, 'cache-secs': '2.5'},
          bps: null,
        )['cache-pause-wait'],
        '2.500',
      );
    },
  );

  test('invalid / disabled limits do not opt into forced buffering', () {
    expect(options(base: {...settings, 'cache-secs': 'NaN'}), isEmpty);
    expect(options(base: {...settings, 'cache-secs': '1.0'}), isEmpty);
    expect(options(base: {...settings, 'demuxer-max-bytes': '0'}), isEmpty);
    expect(options(base: const {}), isEmpty);
  });
}
