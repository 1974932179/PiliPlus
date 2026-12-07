import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/setting/models/privacy_settings.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Select extends Fake implements MultiSelectBase<HistoryItemModel> {
  @override
  final RxBool enableMultiSelect = RxBool(false);

  @override
  void onSelect(HistoryItemModel item) => item.checked = !item.checked;
}

class _Pages extends NavigatorObserver {
  int pushedPages = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) pushedPages++;
  }
}

void main() {
  const action = '检查点赞记录';
  const setting = '检查单条视频的点赞记录';
  const aid = 170001;
  final bv = IdUtils.av2bv(aid);
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('pili-like-check-entry-');
    Hive.init(tmp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    await Accounts.init(); // Anonymous; no live account or server traffic.
  });
  tearDownAll(() async {
    await Hive.close();
    await tmp.delete(recursive: true);
  });

  Future<void> show(WidgetTester t, Widget child, _Pages pages) => t.pumpWidget(
    MaterialApp(
      navigatorObservers: [pages],
      home: Scaffold(
        body: Center(child: SizedBox(width: 360, height: 110, child: child)),
      ),
    ),
  );

  HistoryItemModel entry(History h) => HistoryItemModel(
    history: h,
    title: '普通视频',
    kid: 11,
    videos: 1,
    viewAt: 1600000000,
  );

  test(
    'archive identity prefers the BV and only falls back to a valid aid',
    () {
      expect(
        History(
          business: 'archive',
          bvid: 'b${bv.substring(1)}',
          oid: aid + 1,
        ).archiveBvid,
        bv,
      );
      expect(
        History(business: 'archive', bvid: 'invalid', oid: aid).archiveBvid,
        bv,
      );
      expect(
        History(business: 'archive', oid: IdUtils.MAX_AID).archiveBvid,
        isNull,
      );
    },
  );

  testWidgets('history overflow checks one BV without opening the video', (
    t,
  ) async {
    final pages = _Pages();
    final select = _Select();
    final item = entry(History(business: 'archive', oid: aid, cid: 23));
    final marks = GStorage.localLikeMarks;
    final beforeMarks = marks.box.toMap();
    final beforeRevision = marks.actionRevision;
    await show(
      t,
      HistoryItem(item: item, ctr: select, onDelete: (_, _) => fail('delete')),
      pages,
    );
    await t.tap(find.byTooltip('功能菜单'));
    await t.pumpAndSettle();
    expect(find.text('删除记录'), findsOneWidget);
    expect(find.text('稍后再看'), findsOneWidget);
    if (!BuildConfig.localLikeRetention) {
      expect(find.text(action), findsNothing);
      return;
    }
    await t.tap(find.text(action));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining(bv, findRichText: true), findsWidgets);
    expect(pages.pushedPages, 1); // Home only; menu/dialog are popup routes.
    expect(item.checked, isFalse);
    expect(select.enableMultiSelect.value, isFalse);
    expect(marks.box.toMap(), beforeMarks);
    expect(marks.actionRevision, beforeRevision);
  });

  testWidgets('invalid or non-video history never offers the video check', (
    t,
  ) async {
    for (final h in [
      for (final kind in ['pgc', 'live', 'article', 'cheese', null])
        History(business: kind, bvid: bv, oid: aid),
      History(business: 'archive', bvid: 'invalid', oid: -1),
    ]) {
      final item = entry(h);
      await show(
        t,
        HistoryItem(item: item, ctr: _Select(), onDelete: (_, _) {}),
        _Pages(),
      );
      await t.tap(find.byTooltip('功能菜单'));
      await t.pumpAndSettle();
      expect(find.text(action), findsNothing);
      expect(find.text('删除记录'), findsOneWidget);
      await t.tapAt(const Offset(2, 2)); // Dismiss just the row menu.
      await t.pumpAndSettle();
    }
  });

  testWidgets('long pressing the row still selects it', (t) async {
    final item = entry(History(business: 'archive', bvid: bv));
    final select = _Select();
    final pages = _Pages();
    await show(
      t,
      HistoryItem(item: item, ctr: select, onDelete: (_, _) {}),
      pages,
    );
    await t.longPress(find.text('普通视频'));
    await t.pumpAndSettle();
    expect(select.enableMultiSelect.value, isTrue);
    expect(item.checked, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(pages.pushedPages, 1);
  });

  testWidgets('privacy fallback opens an empty manual input', (t) async {
    final entries = privacySettings.where((m) => m.title == setting);
    if (!BuildConfig.localLikeRetention) {
      expect(entries, isEmpty);
      return;
    }
    final pages = _Pages();
    await show(t, entries.single.widget, pages);
    await t.tap(find.text(setting));
    await t.pumpAndSettle();
    final input = t.widget<EditableText>(find.byType(EditableText));
    expect(input.controller.text, isEmpty);
    expect(find.text('检查'), findsOneWidget);
    expect(pages.pushedPages, 1);
  });
}
