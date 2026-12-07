import 'dart:io';

import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicItemModel;
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/dynamics/widgets/video_panel.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/member_home/widgets/video_card_v_member_home.dart';
import 'package:PiliPlus/pages/member_video/widgets/video_card_h_member_video.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/local_watch_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Main extends Fake implements LoginAccount {
  @override
  int get mid => 123;
}

class _Select extends Fake implements MultiSelectBase<HistoryItemModel> {
  @override
  final RxBool enableMultiSelect = RxBool(false);
}

void main() {
  const aid = 170001;
  final bv = IdUtils.av2bv(aid);
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('pili-liked-cards-');
    Hive.init(tmp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    GStorage.localWatchMarks = LocalWatchMarks(
      await Hive.openBox<int>('watched'),
    );
    await Accounts.init();
    Accounts.accountMode[AccountType.main.index] = _Main();
    await GStorage.localLikeMarks.record(123, bv, liked: true);
  });
  tearDownAll(() async {
    await Hive.close();
    await tmp.delete(recursive: true);
  });

  Future<void> show(WidgetTester t, Widget w, {double height = 110}) =>
      t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(width: 320, height: height, child: w),
            ),
          ),
        ),
      );

  testWidgets(
    'history and its Mine preview mark archives, not reused room/article/episode IDs',
    (t) async {
      for (final kind in ['archive', 'live', 'article', 'pgc', 'cheese']) {
        final entry = HistoryItemModel(
          title: 'Video',
          history: History(business: kind, oid: aid),
          videos: 1,
          viewAt: 1600000000,
        );
        for (final card in [
          HistoryItem(item: entry, ctr: _Select(), onDelete: (_, _) {}),
          MineHistoryItem(item: entry, onPop: () {}),
        ]) {
          await show(t, card, height: card is HistoryItem ? 110 : 180);
          expect(
            find.text('之前点过赞'),
            kind == 'archive' ? findsOneWidget : findsNothing,
          );
        }
      }
    },
  );

  testWidgets(
    'space home and submissions use the video identity, not the UP or a season ID',
    (t) async {
      for (final id in [aid, aid + 1]) {
        for (final special in [false, true]) {
          final entry = SpaceArchiveItem.fromJson({
            'title': 'Test',
            'param': '$id',
            'goto': 'av',
            'is_pgc': special,
            'author': 'UP',
            'play': 1,
            'danmaku': 1,
          });
          await show(t, VideoCardVMemberHome(entry), height: 275);
          expect(
            find.text('之前点过赞'),
            !special && id == aid ? findsOneWidget : findsNothing,
          );
          entry.bvid = IdUtils.av2bv(id);
          entry.param = null;
          await show(t, VideoCardHMemberVideo(videoItem: entry), height: 110);
          expect(
            find.text('之前点过赞'),
            !special && id == aid ? findsOneWidget : findsNothing,
          );
        }
      }
    },
  );

  testWidgets(
    'UP dynamic shows my video mark but excludes it from share images',
    (t) async {
      final item = DynamicItemModel.fromJson({
        'type': 'DYNAMIC_TYPE_AV',
        'modules': {
          'module_dynamic': {
            'major': {
              'archive': {
                'aid': aid,
                'bvid': bv,
                'cover': '',
                'title': 'Video',
              },
            },
          },
        },
      });
      for (final saving in [false, true]) {
        await show(
          t,
          Builder(
            builder: (context) => videoSeasonWidget(
              context,
              floor: 1,
              theme: Theme.of(context),
              item: item,
              isSave: saving,
              isDetail: false,
            ),
          ),
          height: 260,
        );
        expect(find.text('之前点过赞'), saving ? findsNothing : findsOneWidget);
      }
    },
  );

  testWidgets(
    'dynamic video badges use the displayed archive even without cover; '
    'never substitute a collection id, PGC id or export private marks',
    (t) async {
      for (final (type, field, video, marked) in [
        ('AV', 'archive', {'bvid': bv}, true),
        ('UGC_SEASON', 'ugc_season', {'aid': aid, 'id': aid + 1}, true),
        ('UGC_SEASON', 'ugc_season', {'aid': aid + 1, 'id': aid}, false),
        ('UGC_SEASON', 'ugc_season', {'id': aid}, false),
        ('PGC', 'pgc', {'aid': aid, 'bvid': bv}, false),
      ]) {
        final item = DynamicItemModel.fromJson({
          'type': 'DYNAMIC_TYPE_$type',
          'modules': {
            'module_dynamic': {
              'major': {
                field: {...video, 'title': 'Video'},
              },
            },
          },
        });
        for (final (floor, detail, saving) in [
          (1, false, false), // timeline, UP and topic list
          (1, true, false), // detail
          (3, false, false), // embedded original on a forwarded card
          (1, true, true), // share image
        ]) {
          await show(
            t,
            Builder(
              builder: (context) => videoSeasonWidget(
                context,
                floor: floor,
                theme: Theme.of(context),
                item: item,
                isSave: saving,
                isDetail: detail,
              ),
            ),
          );
          expect(
            find.text('之前点过赞'),
            marked && !saving ? findsOneWidget : findsNothing,
            reason: '$type, $field, floor=$floor detail=$detail saving=$saving',
          );
        }
      }
    },
  );

  testWidgets(
    'a mounted history card updates when a video post is liked or unliked',
    (t) async {
      final video = IdUtils.av2bv(aid + 10);
      final entry = HistoryItemModel(
        title: 'Video',
        history: History(business: 'archive', bvid: video),
        videos: 1,
        viewAt: 1600000000,
      );
      final marks = GStorage.localLikeMarks;
      final watched = GStorage.localWatchMarks!;
      await show(
        t,
        HistoryItem(item: entry, ctr: _Select(), onDelete: (_, _) {}),
      );
      expect(find.text('之前点过赞'), findsNothing);
      expect(find.text('看过'), findsNothing);
      await t.runAsync(
        () => watched.addProgress(456, video, const Duration(seconds: 10)),
      );
      await t.runAsync(
        () => watched.addProgress(123, video, const Duration(seconds: 9)),
      );
      await t.pumpAndSettle();
      expect(find.text('看过'), findsNothing);
      await t.runAsync(
        () => watched.addProgress(123, video, const Duration(seconds: 1)),
      );
      await t.pumpAndSettle();
      expect(find.text('看过'), findsOneWidget);
      expect(find.text('之前点过赞'), findsNothing);
      Future<void> update(int mid, bool liked) async {
        await t.runAsync(
          () => marks.recordDynamic(mid, video, '12345', liked: liked),
        );
        await t.pumpAndSettle();
      }

      await update(456, true);
      expect(find.text('之前点过赞'), findsNothing);
      await update(123, true);
      expect(find.text('之前点过赞'), findsOneWidget);
      expect(find.text('看过'), findsOneWidget);
      await update(123, false);
      expect(find.text('之前点过赞'), findsNothing);
      expect(find.text('看过'), findsOneWidget);
    },
  );
}
