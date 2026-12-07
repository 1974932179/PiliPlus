import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_interactions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/end_screen_action_fixture.dart';

void main() {
  testWidgets(
    'landscape actions share live state, dialogs and tap targets with details',
    (t) async {
      final c = EndScreenActionFixture();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                VideoEndFollowButton(controller: c, bvid: 'fixture'),
                VideoEndInteractionActions(controller: c, bvid: 'fixture'),
              ],
            ),
          ),
        ),
      );
      final actions = find.byType(ActionItem);
      expect(c.calls, isEmpty);
      expect(t.widget<ActionItem>(actions.at(0)).selectStatus, isTrue);
      for (final s in ['+ 关注', '点赞', '不喜欢', '投币', '收藏']) {
        await t.tap(find.text(s));
        await t.pumpAndSettle();
      }
      await t.longPress(find.text('收藏'));
      expect(c.calls, [
        'follow',
        'guard',
        'like',
        'guard',
        'dislike',
        'coin dialog',
        'favorite:false',
        'favorite:true',
      ]);
      expect(find.text('已关注'), findsOneWidget);
      expect(t.widget<ActionItem>(actions.at(0)).selectStatus, isFalse);
      expect(t.widget<ActionItem>(actions.at(1)).selectStatus, isTrue);
      // The old panel is still painted for a frame during navigation.
      c.calls.clear();
      c.bvid = 'next';
      await t.tap(find.text('投币'));
      await t.tap(find.text('已关注'));
      expect(c.calls, isEmpty);
      c.videoDetail.value = VideoDetailData(bvid: c.bvid);
      await t.pumpAndSettle();
      expect(actions, findsNothing);
      expect(find.text('已关注'), findsNothing);
    },
  );
}
