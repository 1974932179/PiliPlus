import 'dart:io';

import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models_new/member/season_web/data.dart';
import 'package:PiliPlus/models_new/space/space_archive/data.dart';
import 'package:PiliPlus/models_new/space/space_season_series/season.dart';
import 'package:PiliPlus/models_new/sub/sub_detail/data.dart';
import 'package:PiliPlus/models_new/sub/sub_detail/media.dart';
import 'package:PiliPlus/pages/member_season_series/widget/season_series_card.dart';
import 'package:PiliPlus/pages/member_video/widgets/video_card_h_member_video.dart';
import 'package:PiliPlus/pages/subscription_detail/widget/sub_video_card.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Main extends Fake implements LoginAccount {
  @override
  int get mid => 123;
}

void main() {
  const aid = 170001;
  final bv = IdUtils.av2bv(aid);
  test(
    'an unrecognized resource type cannot break or mark its collection row',
    () {
      expect(
        SubDetailItemModel.fromJson({'type': '2', 'id': aid}).archiveBvid,
        bv,
      );
      expect(
        SubDetailItemModel.fromJson({'type': 'other', 'bvid': bv}).archiveBvid,
        isNull,
      );
    },
  );
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili-creator-collection-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    await Accounts.init();
    Accounts.accountMode[AccountType.main.index] = _Main();
    await GStorage.localLikeMarks.record(123, bv, liked: true);
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> show(WidgetTester t, Iterable<Widget> cards) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          itemExtent: 94,
          children: [for (final card in cards) card],
        ),
      ),
    ),
  );

  void check(WidgetTester t, List<bool> expected) {
    for (final (i, liked) in expected.indexed) {
      final row = find.byKey(ValueKey(i));
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('之前点过赞')),
        liked ? findsOneWidget : findsNothing,
        reason: 'row $i',
      );
    }
  }

  testWidgets(
    'creator season and series contents use each actual archive, not the container',
    (t) async {
      final archive = SpaceArchiveData.fromJson({
        'item': [
          for (final id in [aid + 1, aid])
            {
              'title': 'Video $id',
              'goto': 'av',
              'param': '$id',
              'author': 'UP',
            },
        ],
      }).item!;
      final web = SeasonWebData.fromJson({
        'archives': [
          for (final id in [aid + 1, aid])
            {
              'title': 'Video $id',
              'aid': id,
              'stat': {'view': 1, 'danmaku': 1},
              'duration': 30,
              'pubdate': 1600000000,
              'upMid': 456,
            },
        ],
      }).archives!;
      await show(t, [
        for (final (i, item) in archive.indexed)
          VideoCardHMemberVideo(key: ValueKey(i), videoItem: item),
        for (final (i, item) in web.indexed)
          VideoCardH(key: ValueKey(2 + i), videoItem: item),
        for (final (i, field) in ['season_id', 'series_id'].indexed)
          SeasonSeriesCard(
            key: ValueKey(4 + i),
            onTap: () {},
            item: SpaceSsModel.fromJson({
              'meta': {
                field: aid,
                'total': 2,
                'name': 'Collection',
                'ptime': 1600000000,
              },
            }),
          ),
      ]);
      check(t, [false, true, false, true, false, false]);
    },
  );

  testWidgets(
    'subscribed collection identifies each video independent of container, order and foreign ids',
    (t) async {
      final rows = [
        {'bvid': bv, 'id': aid + 1},
        {'bvid': IdUtils.av2bv(aid + 1), 'id': aid},
        {'type': 2, 'id': aid}, // explicit archive type
        {'id': aid}, // ambiguous media id, not an aid
        {'type': 24, 'id': aid, 'bvid': bv}, // PGC, not a video archive mark
        {'bv_id': bv}, // alternate BV field
      ];
      for (final reverse in [false, true]) {
        final data = SubDetailData.fromJson({
          'medias': [
            for (final row in rows)
              {'title': 'Media', 'duration': 42, 'pubtime': 1600000000, ...row},
          ],
        }, pageDesc: reverse);
        await show(t, [
          for (final (i, item) in data.medias!.indexed)
            SubVideoCardH(key: ValueKey(i), videoItem: item),
        ]);
        final marked = [true, false, true, false, false, true];
        check(t, reverse ? marked.reversed.toList() : marked);
      }
    },
  );
}
