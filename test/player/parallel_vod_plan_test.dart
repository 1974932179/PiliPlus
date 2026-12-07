import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/plugin/pl_player/utils/btr/playback_plan.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Settings extends Fake implements Box<dynamic> {
  final _items = <dynamic, dynamic>{};
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _items[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, dynamic value) async {
    _items[key] = value;
  }
}

void main() {
  const v = 'https://v.bilivideo.com/test-video',
      a = 'https://a.bilivideo.cn/test-audio';
  const backup = 'https://v2.bilivideo.com/test-video';
  ParallelVodPlan? plan({
    bool enabled = true,
    bool eligible = true,
    String video = v,
    String? audio = a,
    List<String> videos = const [v, backup],
    List<String> audios = const [a],
  }) => ParallelVodPlan.select(
    enabled: enabled,
    eligible: eligible,
    cellular: false,
    videoUrl: video,
    audioUrl: audio,
    videoCandidates: videos,
    audioCandidates: audios,
  );
  testWidgets(
    'actual setting starts off, and toggling persists the routing choice',
    (tester) async {
      GStorage.setting = _Settings();
      Future<void> mount() => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: parallelVodSwitch.widget)),
      );
      await mount();
      expect(plan(enabled: Pref.parallelVodVideo), isNull);
      await tester.tap(find.text('原画质多线路播放（实验）'));
      await tester.pumpAndSettle();
      expect(
        plan(enabled: Pref.parallelVodVideo)?.video.map((u) => u.toString()),
        [v, backup],
      );
      await tester.pumpWidget(const SizedBox());
      await mount();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(plan(enabled: Pref.parallelVodVideo), isNull);
    },
  );
  test('only the selected exact video and audio may enter a relay', () {
    expect(plan(eligible: false), isNull);
    expect(plan(video: 'https://edited.bilivideo.com/test-video'), isNull);
    expect(plan(audios: const []), isNull);
    expect(plan(videos: const [v, 'https://example.org/test-video'])!.video, [
      Uri.parse(v),
    ]);
    expect(plan(audio: '', audios: const [])!.audio, isEmpty);
    expect(
      plan(
        video: 'http://v.bilivideo.com/test-video',
        videos: const ['http://v.bilivideo.com/test-video'],
      ),
      isNull,
    );
    expect(plan(audios: const [a, v])!.audio.first.toString(), a);
  });
}
