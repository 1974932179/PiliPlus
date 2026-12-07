import 'dart:async';

import 'package:PiliPlus/common/widgets/video_like_check_dialog.dart';
import 'package:PiliPlus/utils/video_like_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const bv = 'BV17x411w7KC';
  const missing = VideoLikeCheckResult(
    LocalLikeEvidence.none,
    RemoteVideoLike.liked,
  );

  Future<void> show(
    WidgetTester t,
    Future<VideoLikeCheckResult> Function(String) check, {
    String? fixed,
  }) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: VideoLikeCheckDialog(bvid: fixed, check: check),
      ),
    ),
  );

  testWidgets('manual entry never looks up pasted URLs or invalid IDs', (
    t,
  ) async {
    final queried = <String>[];
    await show(t, (id) async {
      queried.add(id);
      return missing;
    });
    final field = find.byType(TextField);
    for (final bad in [
      'https://b23.tv/example',
      'https://example.org/video/$bv',
      'https://www.bilibili.com/video/%FF',
      'https://www.bilibili.com@other.example/video/$bv',
      'BV123',
    ]) {
      await t.enterText(field, bad);
      await t.pump();
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, '检查')).onPressed,
        isNull,
      );
    }
    await t.enterText(field, 'https://www.bilibili.com/video/$bv/?from=ignore');
    await t.pump();
    expect(queried, isEmpty);
    await t.tap(find.text('检查'));
    await t.pumpAndSettle();
    expect(queried, [bv]);
    expect(find.text('本机角标：未找到'), findsOneWidget);
    expect(find.text('B 站视频点赞：已赞'), findsOneWidget);
    await t.enterText(field, 'BV1xx411c7mD');
    await t.pump();
    expect(find.text('B 站视频点赞：已赞'), findsNothing);
    expect(queried, [bv]);
  });

  testWidgets(
    'history entry checks selected ID once; both local and remote stay visible',
    (t) async {
      final pending = Completer<VideoLikeCheckResult>();
      final calls = <String>[];
      await show(t, (id) {
        calls.add(id);
        return pending.future;
      }, fixed: bv);
      expect(calls, [bv]);
      expect(find.text('视频：$bv'), findsOneWidget);
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, '检查')).onPressed,
        isNull,
      );
      pending.complete(
        const VideoLikeCheckResult(
          LocalLikeEvidence.dynamicPost,
          RemoteVideoLike.notLiked,
        ),
      );
      await t.pumpAndSettle();
      expect(calls, [bv]);
      expect(find.text('本机角标：有（动态点赞）'), findsOneWidget);
      expect(find.text('B 站视频点赞：未赞'), findsOneWidget);
    },
  );

  testWidgets(
    'errors are safe and retryable without changing the selected video',
    (t) async {
      var attempt = 0;
      await show(t, (id) async {
        expect(id, bv);
        if (++attempt == 1) throw Exception('sensitive-fake-error');
        return const VideoLikeCheckResult(
          LocalLikeEvidence.video,
          RemoteVideoLike.failed,
        );
      }, fixed: bv);
      await t.pumpAndSettle();
      expect(find.textContaining('sensitive-fake-error'), findsNothing);
      expect(find.text('检查未完成，请稍后重试。'), findsOneWidget);
      await t.tap(find.text('重新检查'));
      await t.pumpAndSettle();
      expect(find.text('本机角标：有（视频点赞）'), findsOneWidget);
      expect(find.text('B 站视频点赞：查询失败'), findsOneWidget);
      expect(attempt, 2);
    },
  );

  testWidgets('dismissed dialog ignores a late reply', (t) async {
    final pending = Completer<VideoLikeCheckResult>();
    await show(t, (_) => pending.future, fixed: bv);
    await t.pumpWidget(const SizedBox());
    pending.complete(missing);
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
