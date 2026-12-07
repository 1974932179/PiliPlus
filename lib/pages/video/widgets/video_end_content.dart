import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_card/local_like_badge.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart'
    show pushVideoH;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:material_ui/material_ui.dart';

const _white = Colors.white;
const _muted = Colors.white70;
const _small = TextStyle(fontSize: 11, height: 1.16, color: _muted);
const _title = TextStyle(fontSize: 14, height: 1.22, color: _white);

/// Drawn over the still-mounted playing surface; no opaque route or fake frame.
class VideoEndPanelContent extends StatelessWidget {
  const VideoEndPanelContent({
    super.key,
    required this.bvid,
    this.fullscreen = false,
    this.videoTitle,
    required this.ownerName,
    required this.ownerFace,
    this.onOwner,
    required this.onReplay,
    required this.onShare,
    required this.onDismiss,
    required this.showRelated,
    required this.recommendations,
    required this.onRetry,
    this.onRecommendation,
    this.followButton,
    this.interactionActions,
    this.onHome,
    this.onMore,
    this.onBack,
  });

  final String bvid;
  final bool fullscreen, showRelated;
  final String? videoTitle, ownerName, ownerFace;
  final VoidCallback? onOwner, onHome, onMore, onBack;
  final VoidCallback onReplay, onShare, onDismiss, onRetry;
  final LoadingState<List<HotVideoItemModel>?> recommendations;
  final ValueChanged<HotVideoItemModel>? onRecommendation;
  final Widget? followButton, interactionActions;

  List<HotVideoItemModel> _distinct() {
    final items = <HotVideoItemModel>[];
    final seenBv = {bvid}, seenAid = <int>{};
    if (recommendations case Success(:final response) when showRelated) {
      for (final item in response ?? const <HotVideoItemModel>[]) {
        final bv = item.bvid, aid = item.aid;
        if (bv == null ||
            bv.isEmpty ||
            seenBv.contains(bv) ||
            seenAid.contains(aid) ||
            (aid != null &&
                aid > 0 &&
                aid < IdUtils.MAX_AID &&
                IdUtils.av2bv(aid) == bvid)) {
          continue;
        }
        seenBv.add(bv);
        if (aid != null && aid > 0) seenAid.add(aid);
        items.add(item);
      }
    }
    return items;
  }

  void _play(HotVideoItemModel item) => (onRecommendation ?? pushVideoH)(item);

  @override
  Widget build(BuildContext context) {
    final items = _distinct();
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '播放结束',
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xb9000000), Color(0xb0000000), Color(0xd9000000)],
            ),
          ),
          child: SafeArea(
            top: fullscreen,
            bottom: fullscreen,
            left: fullscreen,
            right: fullscreen,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                final wide =
                    fullscreen && size.width >= 480 && size.width > size.height;
                if (size.height < 88) {
                  return Row(
                    children: [
                      _back(),
                      const Spacer(),
                      _EndAction(
                        '重播',
                        Icons.replay_rounded,
                        onReplay,
                        iconOnly: true,
                      ),
                      _EndAction(
                        '分享',
                        Icons.share_outlined,
                        onShare,
                        iconOnly: true,
                      ),
                    ],
                  );
                }
                return wide
                    ? _landscape(context, size, items)
                    : _inline(context, size, items.firstOrNull);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _back() => IconButton(
    onPressed: onBack ?? onDismiss,
    tooltip: '返回',
    color: _white,
    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
  );

  Widget _nav({required bool wide}) => Row(
    children: [
      _back(),
      if (!wide && onHome != null)
        IconButton(
          onPressed: onHome,
          color: _white,
          tooltip: '返回主页',
          icon: const Icon(Icons.home_outlined, size: 22),
        ),
      const Spacer(),
      if (!wide && onMore != null)
        IconButton(
          onPressed: onMore,
          color: _white,
          tooltip: '更多',
          icon: const Icon(Icons.more_vert, size: 21),
        ),
    ],
  );

  Widget _status() => switch (recommendations) {
    Loading() => const SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(
        color: _white,
        strokeWidth: 2,
        semanticsLabel: '加载相关推荐',
      ),
    ),
    Error() => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('暂时加载不了推荐', style: _small),
        TextButton(
          onPressed: onRetry,
          child: const Text('重新加载', style: TextStyle(color: _white)),
        ),
      ],
    ),
    _ => const Text('暂无相关推荐', style: _small),
  };

  Widget _inline(BuildContext context, Size size, HotVideoItemModel? item) {
    final scaler = MediaQuery.textScalerOf(context);
    final narrow = size.width < 300;
    final oneLine = size.height < 200 && scaler.scale(14) > 19;
    final thumbW = math.min(size.width * .325, 178.0);
    final middleMin = !showRelated
        ? 0.0
        : scaler.scale(11) * 1.2 +
              6 +
              (item == null
                  ? 44.0
                  : math.max(
                      thumbW * 9 / 16,
                      scaler.scale(14) * 1.22 * (oneLine ? 1 : 2) +
                          scaler.scale(11) * 1.16 +
                          30,
                    ));
    final innerHeight = math.max(size.height, 76 + middleMin);
    final body = SizedBox(
      height: innerHeight,
      child: Column(
        children: [
          SizedBox(height: 38, child: _nav(wide: false)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: !showRelated
                    ? const SizedBox.shrink()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('推荐视频', style: _small),
                          const SizedBox(height: 5),
                          if (item == null)
                            _status()
                          else
                            InkWell(
                              onTap: () => _play(item),
                              child: Row(
                                children: [
                                  _Cover(
                                    item: item,
                                    width: thumbW,
                                    overlayPlay: true,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: _title,
                                          maxLines: oneLine ? 1 : 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (item.owner.name?.isNotEmpty == true)
                                          _Byline(item.owner.name!),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: _Stats(item),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 3),
                                            DecoratedBox(
                                              decoration: const ShapeDecoration(
                                                color: Colors.white24,
                                                shape: StadiumBorder(),
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                child: Text(
                                                  '立即播放',
                                                  style: TextStyle(
                                                    color: _white,
                                                    fontSize: narrow ? 11 : 12,
                                                    height: 1.1,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 38,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  _EndAction('重播', Icons.replay_rounded, onReplay),
                  const SizedBox(width: 8),
                  _EndAction('分享', Icons.share_outlined, onShare),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // The sliver header can shrink live while the user's text is enlarged.
    return innerHeight > size.height
        ? SingleChildScrollView(primary: false, child: body)
        : body;
  }

  Widget _landscape(
    BuildContext context,
    Size size,
    List<HotVideoItemModel> items,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final inset = (size.width * .045).clamp(14.0, 54.0);
    final cardW = (size.width * .181).clamp(118.0, 236.0);
    final tileH =
        cardW * 9 / 16 + scaler.scale(14) * 2.65 + scaler.scale(11) * 1.4 + 12;
    final ownerW = math.min(size.width * .31, 240.0);
    final header = Row(
      children: [
        SizedBox(
          width: ownerW,
          child: Row(
            children: [
              InkWell(
                onTap: onOwner,
                child: ownerFace?.isNotEmpty == true
                    ? NetworkImgLayer(
                        src: ownerFace,
                        width: 48,
                        height: 48,
                        type: .avatar,
                      )
                    : const CircleAvatar(
                        radius: 24,
                        backgroundColor: Colors.white24,
                        child: Icon(Icons.person_outline, color: _white),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: onOwner,
                      child: Text(
                        ownerName?.isNotEmpty == true ? ownerName! : '未知作者',
                        style: _title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (followButton != null) ...[
                      const SizedBox(height: 4),
                      followButton!,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: SingleChildScrollView(
              primary: false,
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EndAction(
                    '重播',
                    Icons.replay_rounded,
                    onReplay,
                    stacked: true,
                  ),
                  if (interactionActions != null) ...[
                    const SizedBox(
                      height: 33,
                      child: VerticalDivider(width: 12, color: Colors.white24),
                    ),
                    interactionActions!,
                  ],
                  _EndAction(
                    '分享',
                    Icons.share_outlined,
                    onShare,
                    stacked: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    // Short split-screen windows can scroll vertically; the cards themselves
    // remain a single horizontal shelf, not a second vertical feed.
    return SingleChildScrollView(
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(left: math.max(0.0, inset - 14)),
            child: SizedBox(height: 34, child: _nav(wide: true)),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 6, 12, 12),
            child: header,
          ),
          const Divider(height: 1, color: Colors.white24),
          if (showRelated) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 14, 8, 9),
              child: const Text('推荐视频', style: _title),
            ),
            if (items.isEmpty)
              Padding(
                padding: EdgeInsets.only(left: inset),
                child: _status(),
              )
            else
              SizedBox(
                height: tileH,
                child: ListView.separated(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: inset, right: 16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, index) {
                    final item = items[index];
                    return SizedBox(
                      width: cardW,
                      child: InkWell(
                        key: ValueKey(item.bvid),
                        onTap: () => _play(item),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Cover(
                              item: item,
                              width: cardW,
                              overlayPlay: false,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              item.title,
                              style: _title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            if (item.owner.name?.isNotEmpty == true)
                              _Byline(item.owner.name!),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats(this.item);
  final HotVideoItemModel item;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      if (item.stat.view != null)
        StatWidget(type: .play, value: item.stat.view, color: _muted),
      if (item.stat.danmu != null)
        StatWidget(type: .danmaku, value: item.stat.danmu, color: _muted),
    ],
  );
}

class _Byline extends StatelessWidget {
  const _Byline(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.account_box_outlined, size: 12, color: _muted),
      const SizedBox(width: 3),
      Flexible(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _small,
        ),
      ),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.item,
    required this.width,
    required this.overlayPlay,
  });
  final HotVideoItemModel item;
  final double width;
  final bool overlayPlay;

  @override
  Widget build(BuildContext context) {
    final height = width * 9 / 16;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (item.cover?.isNotEmpty == true)
              NetworkImgLayer(
                src: item.cover,
                width: width,
                height: height,
                borderRadius: BorderRadius.zero,
              )
            else
              const ColoredBox(color: Color(0xff34353a)),
            if (overlayPlay)
              const Center(
                child: Icon(Icons.play_arrow_rounded, size: 25, color: _white),
              ),
            if (!overlayPlay)
              Positioned(
                left: 3,
                bottom: 3,
                right: 46,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(fit: BoxFit.scaleDown, child: _Stats(item)),
                ),
              ),
            if (item.duration > 0)
              PBadge(
                text: DurationUtils.formatDuration(item.duration),
                type: .gray,
                size: .small,
                right: 3,
                bottom: 3,
              ),
            if (item.isLive != true && item.isPugv != true)
              LocalLikeBadge(bvid: item.bvid, aid: item.aid),
          ],
        ),
      ),
    );
  }
}

class _EndAction extends StatelessWidget {
  const _EndAction(
    this.label,
    this.icon,
    this.onTap, {
    this.stacked = false,
    this.iconOnly = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool stacked, iconOnly;

  @override
  Widget build(BuildContext context) {
    final graphic = Icon(icon, color: _white, size: 23);
    if (iconOnly) {
      return IconButton(tooltip: label, onPressed: onTap, icon: graphic);
    }
    final text = Text(label, style: stacked ? _small : _title);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: stacked
              ? SizedBox(
                  width: 38,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      graphic,
                      const SizedBox(height: 4),
                      FittedBox(fit: BoxFit.scaleDown, child: text),
                    ],
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [graphic, const SizedBox(width: 3), text],
                ),
        ),
      ),
    );
  }
}
