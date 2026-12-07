import 'dart:io';

import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show ListExtension;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Main extends Fake implements LoginAccount {
  @override
  int get mid => 123;
}

void main() {
  final seen = IdUtils.av2bv(170001);
  final other = IdUtils.av2bv(170002);
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('pili-collection-queue-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    await Accounts.init();
    Accounts.accountMode[AccountType.main.index] = _Main();
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  testWidgets(
    'collection play-all marks individual videos, never the whole queue',
    (t) async {
      final marks = GStorage.localLikeMarks;
      await t.runAsync(() async {
        await marks.record(123, seen, liked: true);
        await marks.record(456, other, liked: true);
      });
      MediaListItemModel row(String title, int type, String? bv, int id) =>
          MediaListItemModel.fromJson({
            'title': title,
            'type': type,
            'bv_id': bv,
            'id': id,
            'duration': 61,
            'upper': {'name': 'UP'},
            'cnt_info': {'play': 1, 'danmaku': 2},
          });
      final items = [
        row('正在播放但没赞', 2, other, 170002),
        row('有本机记录', 2, seen, 170001),
        row('只有稿件号', 2, null, 170001),
        row('非普通视频', 24, seen, 170001),
      ].obs;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaListPanel(
              mediaList: items,
              bvid: other,
              panelTitle: '播放合集',
              count: items.length,
              desc: false,
              onReverse: () {},
              loadPrevious: null,
              loadMoreMedia: () => fail('no pagination expected'),
              onChangeEpisode: (_) =>
                  fail('displaying marks must not open a video'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder badge(String title) => find.descendant(
        of: find.widgetWithText(InkWell, title),
        matching: find.text('之前点过赞'),
      );
      expect(badge('有本机记录'), findsOneWidget);
      expect(badge('只有稿件号'), findsOneWidget);
      expect(badge('正在播放但没赞'), findsNothing);
      expect(badge('非普通视频'), findsNothing);
      await t.runAsync(() => marks.record(123, seen, liked: false));
      await t.pumpAndSettle();
      expect(find.text('之前点过赞'), findsNothing);
    },
  );
}
