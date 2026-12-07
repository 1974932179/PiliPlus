import 'package:PiliPlus/common/widgets/sliver/video_header.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_viewport.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const viewport = ValueKey('video-window');
  const surface = ValueKey('video-surface');
  const panel = ValueKey('end-panel');

  testWidgets('end panel stays inside the pinned video; comments stay usable', (
    t,
  ) async {
    const videoHeight = 390 * 9 / 16;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 760);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final ended = ValueNotifier(false);
    addTearDown(ended.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    int playerTaps = 0, commentTaps = 0;

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            slivers: [
              VideoHeader(
                minExtent: kToolbarHeight,
                maxExtent: videoHeight,
                minVideoHeight: videoHeight,
                onScrollRatioChanged: (_) {},
                child: SizedBox(
                  key: viewport,
                  height: videoHeight,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ended,
                    child: Focus(
                      key: surface,
                      focusNode: focus,
                      child: Semantics(
                        container: true,
                        label: 'fixture video controls',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => playerTaps++,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                    builder: (_, show, player) => VideoEndViewport(
                      player: player!,
                      panel: show
                          ? SizedBox.expand(
                              key: panel,
                              child: Center(
                                child: TextButton(
                                  onPressed: () => ended.value = false,
                                  child: const Text('重播'),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 900,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: TextButton(
                      onPressed: () => commentTaps++,
                      child: const Text('评论'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final host = find.byKey(viewport),
        video = find.byKey(surface),
        overlay = find.byKey(panel);
    final oldPlayer = t.element(video);
    // Query the accessibility tree, not widgets (the player stays mounted).
    final chrome = find.semantics.byLabel('fixture video controls');
    expect(chrome, findsOne);
    await t.tapAt(t.getTopLeft(host) + const Offset(8, 8));
    expect(playerTaps, 1);
    ended.value = true;
    await t.pump();
    expect(t.getRect(overlay), t.getRect(host));
    expect(t.getSize(overlay), const Size(390, videoHeight));
    expect(
      t.getRect(find.text('评论')).top,
      greaterThanOrEqualTo(t.getRect(overlay).bottom),
    );
    expect(t.element(video), same(oldPlayer));
    expect(chrome, findsNothing);
    expect(focus.canRequestFocus, isFalse);
    await t.tapAt(t.getTopLeft(host) + const Offset(8, 8));
    await t.tap(find.text('评论'));
    expect(playerTaps, 1);
    expect(commentTaps, 1);

    scroll.jumpTo(videoHeight);
    await t.pumpAndSettle();
    expect(t.getSize(overlay).height, kToolbarHeight);
    expect(t.getRect(overlay), t.getRect(host));
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    await t.tap(find.text('重播'));
    await t.pump();
    expect(overlay, findsNothing);
    expect(t.element(video), same(oldPlayer));
    expect(chrome, findsOne);
    expect(focus.canRequestFocus, isTrue);
    await t.tapAt(t.getTopLeft(host) + const Offset(8, 8));
    expect(playerTaps, 2);
  });

  testWidgets(
    'side-by-side details remain outside the video until fullscreen',
    (t) async {
      int detailsTaps = 0;
      Future<void> show(bool full) => t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                const Expanded(
                  child: SizedBox.expand(
                    key: viewport,
                    child: VideoEndViewport(
                      player: ColoredBox(key: surface, color: Colors.black),
                      panel: SizedBox.expand(key: panel),
                    ),
                  ),
                ),
                if (!full)
                  SizedBox(
                    width: 260,
                    child: Center(
                      child: TextButton(
                        onPressed: () => detailsTaps++,
                        child: const Text('简介'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await show(false);
      final overlay = find.byKey(panel);
      final oldPlayer = t.element(find.byKey(surface));
      final embedded = t.getRect(overlay);
      expect(embedded, t.getRect(find.byKey(viewport)));
      expect(embedded.right, lessThan(t.getRect(find.text('简介')).left));
      await t.tap(find.text('简介'));
      expect(detailsTaps, 1);
      await show(true);
      expect(t.getRect(overlay), t.getRect(find.byType(Scaffold)));
      expect(t.getRect(overlay).width, greaterThan(embedded.width));
      expect(t.element(find.byKey(surface)), same(oldPlayer));
    },
  );
}
