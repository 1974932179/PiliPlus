import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_panel.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_interactions.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/local_watch_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import '../support/end_screen_action_fixture.dart';

class _Login extends Fake implements LoginAccount {
  @override
  int get mid => 23;
}

HotVideoItemModel row(int aid, String title, String name) =>
    HotVideoItemModel.fromJson({
      'aid': aid,
      'bvid': IdUtils.av2bv(aid),
      'cid': aid + 1,
      'title': title,
      'duration': 228,
      'owner': {'name': name},
      'stat': {'view': 27000, 'danmaku': 15},
    });

class _Related extends RelatedController {
  _Related() : super(initialBvid: 'old', autoQuery: false);
  final pending = <String, Completer<LoadingState<List<HotVideoItemModel>?>>>{};
  int calls = 0;

  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() {
    calls++;
    final c = Completer<LoadingState<List<HotVideoItemModel>?>>();
    pending[bvid] = c;
    return c.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final current = IdUtils.av2bv(170001);
  final first = row(170002, '城市夜行：在街灯亮起以后', '南街摄影社');
  final second = row(170003, '把傍晚的天空拍进镜头', '小周的生活片段');
  final last = row(170004, '录下一个没有旁白的清晨', '拾光日记');
  const fontPath = String.fromEnvironment('pili.endPreviewFont');
  const previewPath = String.fromEnvironment('pili.endPreviewPath');
  late Directory temp;
  final boundary = GlobalKey();
  late List<String> taps;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('pili-end-panel-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localLikeMarks = LocalLikeMarks(await Hive.openBox('marks'));
    final watched = GStorage.localWatchMarks = LocalWatchMarks(
      await Hive.openBox<int>('watched'),
    );
    await Accounts.init();
    Accounts.accountMode[AccountType.main.index] = _Login();
    await GStorage.localLikeMarks.record(23, first.bvid!, liked: true);
    await GStorage.localLikeMarks.record(23, last.bvid!, liked: true);
    for (final id in [current, first.bvid!, second.bvid!]) {
      await watched.addProgress(23, id, const Duration(seconds: 10));
    }
    if (fontPath.isNotEmpty) {
      final bytes = await File(fontPath).readAsBytes();
      await (FontLoader(
        'Preview CJK',
      )..addFont(Future.value(bytes.buffer.asByteData()))).load();
    }
    if (previewPath.isNotEmpty) {
      // Load exactly the bundled glyphs used by the player and action row.
      final families =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final family in families) {
        final loader = FontLoader(family['family'] as String);
        for (final font in family['fonts'] as List) {
          loader.addFont(rootBundle.load(font['asset'] as String));
        }
        await loader.load();
      }
    }
  });
  setUp(() => taps = []);
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  Future<void> show(
    WidgetTester tester,
    LoadingState<List<HotVideoItemModel>?> recs, {
    bool showRelated = true,
    Size size = const Size(390, 750),
    double scale = 1,
    bool fullscreen = false,
    EdgeInsets padding = EdgeInsets.zero,
    ScrollController? detailScroll,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = EndScreenActionFixture(bvid: current);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorSchemeSeed: const Color(0xffae496c),
          fontFamily: fontPath.isEmpty ? null : 'Preview CJK',
        ),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale), padding: padding),
            child: Builder(
              builder: (_) {
                final panel = RepaintBoundary(
                  key: boundary,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xffae8053),
                          Color(0xff3f846a),
                          Color(0xff63518a),
                        ],
                      ),
                    ),
                    child: VideoEndPanelContent(
                      bvid: current,
                      fullscreen: fullscreen,
                      videoTitle: '城市漫游｜下班后的半小时',
                      ownerName: '一帧之间',
                      ownerFace: null,
                      onOwner: () => taps.add('owner'),
                      onReplay: () => taps.add('replay'),
                      onShare: () => taps.add('share'),
                      onDismiss: () => taps.add('dismiss'),
                      onBack: () => taps.add('back'),
                      onHome: () => taps.add('home'),
                      onMore: () => taps.add('more'),
                      followButton: VideoEndFollowButton(
                        controller: controller,
                        bvid: current,
                      ),
                      interactionActions: VideoEndInteractionActions(
                        controller: controller,
                        bvid: current,
                      ),
                      onRetry: () => taps.add('retry'),
                      onRecommendation: (v) => taps.add(v.bvid!),
                      recommendations: recs,
                      showRelated: showRelated,
                    ),
                  ),
                );
                return detailScroll == null
                    ? panel
                    : PrimaryScrollController(
                        controller: detailScroll,
                        child: panel,
                      );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> snapshot(WidgetTester t, String layout) async {
    if (previewPath.isEmpty) return;
    await t.pumpAndSettle();
    final obj =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await obj.toImage();
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('${previewPath}_$layout.png')
            .writeAsBytes(data!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  for (final (w, h, scale) in [(390.0, 219.0, 1.0), (320.0, 180.0, 1.7)]) {
    testWidgets(
      'embedded ${w}x$h shows just one actionable recommendation over the frame',
      (t) async {
        final outer = ScrollController();
        addTearDown(outer.dispose);
        await show(
          t,
          Success([
            row(170001, 'current', 'owner'),
            first,
            first,
            second,
            last,
          ]),
          size: Size(w, h),
          scale: scale,
          detailScroll: outer,
          padding: const EdgeInsets.only(top: 32, bottom: 24),
        );
        expect(outer.hasClients, isFalse);
        expect(find.text('推荐视频'), findsOneWidget);
        expect(find.text('一帧之间'), findsNothing);
        expect(find.text('点赞'), findsNothing);
        expect(find.text('current'), findsNothing);
        expect(find.text(second.title), findsNothing);
        expect(find.text(first.title).hitTestable(), findsOneWidget);
        expect(find.text('之前点过赞'), findsOneWidget);
        expect(find.text('看过'), findsOneWidget);
        final liked = t.getRect(find.text('之前点过赞'));
        final seen = t.getRect(find.text('看过'));
        final duration = t.getRect(find.text('03:48'));
        expect(liked.right, lessThanOrEqualTo(seen.left));
        expect(seen.bottom, lessThan(duration.top));
        await t.tap(find.text('立即播放').hitTestable());
        await t.ensureVisible(find.text('重播'));
        await t.tap(find.text('重播'));
        await t.tap(find.text('分享'));
        await t.ensureVisible(find.byTooltip('返回'));
        await t.tap(find.byTooltip('返回'));
        await t.tap(find.byTooltip('返回主页'));
        await t.tap(find.byTooltip('更多'));
        expect(taps, [first.bvid!, 'replay', 'share', 'back', 'home', 'more']);
        expect(t.takeException(), isNull);
        if (w == 390) await snapshot(t, 'portrait');
      },
    );
  }
  testWidgets(
    'fullscreen landscape has author, toolbar and one horizontal shelf',
    (t) async {
      final extra = List.generate(
        10,
        (i) => row(170010 + i, '下一条 $i', '另一位UP'),
      );
      await show(
        t,
        Success([
          row(170001, 'current', 'owner'),
          first,
          first,
          second,
          last,
          ...extra,
        ]),
        size: const Size(854, 384),
        fullscreen: true,
      );
      expect(find.byType(ListView), findsOneWidget);
      expect(
        t.widget<ListView>(find.byType(ListView)).scrollDirection,
        Axis.horizontal,
      );
      expect(find.text('一帧之间').hitTestable(), findsOneWidget);
      expect(find.text('+ 关注').hitTestable(), findsOneWidget);
      for (final label in ['不喜欢', '投币', '收藏']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.text('点赞').hitTestable(), findsOneWidget);
      expect(find.text('立即播放'), findsNothing);
      expect(find.text('current'), findsNothing);
      expect(find.text(first.title), findsOneWidget);
      Finder badgeOn(HotVideoItemModel item, String label) => find.descendant(
        of: find.byKey(ValueKey(item.bvid)),
        matching: find.text(label),
      );
      for (final (item, liked, watched) in [
        (first, true, true),
        (second, false, true),
        (last, true, false),
        (extra.first, false, false),
      ]) {
        expect(find.byKey(ValueKey(item.bvid)), findsOneWidget);
        expect(badgeOn(item, '之前点过赞'), liked ? findsOneWidget : findsNothing);
        expect(badgeOn(item, '看过'), watched ? findsOneWidget : findsNothing);
      }
      final a = t.getTopLeft(find.text(first.title)),
          b = t.getTopLeft(find.text(second.title));
      expect(a.dy, closeTo(b.dy, 1));
      expect(a.dx, lessThan(b.dx));
      await t.tap(find.text('一帧之间'));
      await t.tap(find.text('重播'));
      await t.tap(find.text('分享'));
      // The cover badges must not intercept the recommendation tap.
      await t.tapAt(t.getCenter(badgeOn(second, '看过')));
      expect(taps, ['owner', 'replay', 'share', second.bvid!]);
      await snapshot(t, 'landscape');
      await t.drag(find.byType(ListView), const Offset(-540, 0));
      await t.pumpAndSettle();
      expect(find.text(extra[3].title).hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'compact recommendation does not inherit the finished video mark',
    (t) async {
      final fresh = row(170201, '没播过的推荐', 'UP');
      await show(t, Success([fresh]), size: const Size(320, 180));
      expect(find.text(fresh.title), findsOneWidget);
      expect(find.text('看过'), findsNothing);
      expect(find.text('之前点过赞'), findsNothing);
      await t.tap(find.text('立即播放'));
      expect(taps, [fresh.bvid!]);
    },
  );
  testWidgets(
    'embedded, empty, disabled and collapsed controls remain usable',
    (t) async {
      await show(t, const Error('private URI'));
      expect(find.text('private URI'), findsNothing);
      await t.tap(find.text('重新加载'));
      await show(t, const Success([]));
      expect(find.text('暂无相关推荐'), findsOneWidget);
      await show(t, LoadingState.loading());
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await show(
        t,
        Success([first]),
        showRelated: false,
        size: const Size(245, 170),
      );
      expect(find.text('推荐视频'), findsNothing);
      await t.tap(find.text('重播'));
      await t.tap(find.text('分享'));
      await show(t, Success([first]), size: const Size(300, 56), scale: 2);
      await t.tap(find.byTooltip('返回'));
      expect(taps, ['retry', 'replay', 'share', 'back']);
      expect(t.takeException(), isNull);
    },
  );

  test(
    'related data coalesces requests and ignores old-video completion',
    () async {
      final ctrl = _Related();
      addTearDown(ctrl.onClose);
      final old = ctrl.relatedFor('old');
      expect(identical(ctrl.relatedFor('old'), old), isTrue);
      final now = ctrl.relatedFor('new');
      ctrl.pending['new']!.complete(Success([first]));
      await now;
      ctrl.pending['old']!.complete(Success([second]));
      await old;
      expect((await ctrl.relatedFor('new')).data!.single, same(first));
      expect(ctrl.calls, 2);
      final retry = ctrl.relatedFor('new', refresh: true);
      ctrl.pending['new']!.completeError(StateError('no network'));
      expect(await retry, isA<Error>());
      expect(ctrl.calls, 3);
    },
  );
}
