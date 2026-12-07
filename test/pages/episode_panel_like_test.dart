import 'dart:io';

import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/episode_panel_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/arc.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_detail/section.dart';
import 'package:PiliPlus/models_new/video/video_detail/ugc_season.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/episode_panel/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Account extends Fake implements LoginAccount {
  @override
  int get mid => 123;
  @override
  bool get isLogin => true;
}

class _OfflineCovers extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream.empty();
}

class _Ugc extends Fake implements UgcIntroController {
  _Ugc(VideoDetailData model) : videoDetail = model.obs;
  @override
  final Rx<VideoDetailData> videoDetail;
  @override
  final indexNotifier = ValueNotifier(null);
  @override
  int get partIndex => 0;
  @override
  int get sectionIndex => 0;
  @override
  int get seasonIndex => 0;
  @override
  final Map<int?, bool> seasonFavState = {77: false};
  ugc.BaseEpisodeItem? opened;
  @override
  Future<bool> onChangeEpisode(
    ugc.BaseEpisodeItem episode, {
    bool isStein = false,
    bool Function()? stillCurrent,
  }) async {
    opened = episode;
    return true;
  }
}

class _Pgc extends Fake implements PgcIntroController {
  _Pgc(this.pgcItem);
  @override
  final PgcInfoModel pgcItem;
  @override
  final RxInt cid = 200.obs;
  @override
  int get seasonIndex => 0;
  @override
  int get episodeIndex => 0;
}

void main() {
  const target = 170001;
  final bv = IdUtils.av2bv(target);
  late Directory tmp;
  setUpAll(() async {
    CachedNetworkImageProvider.defaultCacheManager = _OfflineCovers();
    tmp = await Directory.systemTemp.createTemp('pili-season-list-badge-');
    Hive.init(tmp.path);
    GStorage.setting = await Hive.openBox('setting');
    // Don't let layout's first-read preference migration start a real file
    // write inside the widget test's fake clock.
    await GStorage.setting.put(SettingBoxKey.horizontalScreen, false);
    GStorage.localCache = await Hive.openBox('localCache');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    await Accounts.init();
    Accounts.accountMode[AccountType.main.index] = _Account();
    await GStorage.localLikeMarks.record(123, bv, liked: true);
    await GStorage.localLikeMarks.record(
      999,
      IdUtils.av2bv(target + 1),
      liked: true,
    );
  });
  tearDownAll(() async {
    await Hive.close();
    await tmp.delete(recursive: true);
  });
  Future<void> show(
    WidgetTester t,
    CommonIntroController ctr,
    EpisodeType type, {
    bool side = true,
  }) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: side ? 350 : 390,
            height: 560,
            child: EpisodePanel(
              key: UniqueKey(),
              enableSlide: false,
              type: type,
              isSidePanel: side,
              episodeType: .episode,
              introController: ctr,
            ),
          ),
        ),
      ),
    ),
  );
  Finder badgeIn(String title) {
    final tile = find
        .ancestor(of: find.text(title), matching: find.byType(InkWell))
        .first;
    return find.descendant(of: tile, matching: find.text('之前点过赞'));
  }

  for (final side in [false, true]) {
    testWidgets(
      'UGC collection ${side ? 'side' : 'sheet'}: per-video badge, sparse IDs and no cover',
      (t) async {
        final items = [
          ugc.EpisodeItem(
            title: 'BV wins',
            pages: [],
            bvid: bv,
            aid: target + 1,
            arc: Arc(pic: 'https://example.invalid/cover.jpg'),
          ),
          ugc.EpisodeItem(
            title: 'AID only',
            pages: [],
            bvid: 'bad',
            aid: target,
          ),
          ugc.EpisodeItem(
            title: 'Arc AID',
            arc: Arc(aid: target),
          ),
          ugc.EpisodeItem(
            title: 'Not liked here',
            pages: [],
            aid: target + 1,
            id: target,
            cid: target,
            seasonId: target,
          ),
        ];
        final ctr = _Ugc(
          VideoDetailData(
            seasonId: 77,
            ugcSeason: UgcSeason(sections: [SectionItem(episodes: items)]),
          ),
        );
        await show(t, ctr, .season, side: side);
        expect(badgeIn('BV wins'), findsOneWidget);
        expect(badgeIn('AID only'), findsOneWidget);
        expect(badgeIn('Arc AID'), findsOneWidget);
        expect(badgeIn('Not liked here'), findsNothing);
        await t.runAsync(
          () => GStorage.localLikeMarks.recordDynamic(
            123,
            IdUtils.av2bv(target + 1),
            '88',
            liked: true,
          ),
        );
        await t.pumpAndSettle();
        expect(badgeIn('Not liked here'), findsOneWidget);
        await t.runAsync(
          () => GStorage.localLikeMarks.recordDynamic(
            123,
            IdUtils.av2bv(target + 1),
            '88',
            liked: false,
          ),
        );
        await t.pumpAndSettle();
        expect(badgeIn('Not liked here'), findsNothing);
        expect(
          t.widget<Text>(find.text('BV wins')).style?.fontWeight,
          FontWeight.bold,
        );
        if (side) {
          await t.tapAt(t.getCenter(badgeIn('AID only')));
          await t.pump(const Duration(milliseconds: 250));
          expect(ctr.opened, same(items[1]));
        }
      },
    );
  }

  testWidgets(
    'no archive marks on PGC episodes or individual parts sharing identifiers',
    (t) async {
      final part = Part(cid: target, part: 'A part');
      await show(t, _Ugc(VideoDetailData(bvid: bv, pages: [part])), .part);
      expect(badgeIn('A part'), findsNothing);
      final ep = pgc.EpisodeItem(
        aid: target,
        cid: target,
        bvid: bv,
        title: 'A PGC episode',
      );
      await show(t, _Pgc(PgcInfoModel(episodes: [ep])), .pgc);
      expect(badgeIn('A PGC episode'), findsNothing);
    },
  );
}
