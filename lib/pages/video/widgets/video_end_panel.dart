import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart'
    show pushVideoH;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_content.dart';
import 'package:PiliPlus/pages/video/widgets/video_end_interactions.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

export 'package:PiliPlus/pages/video/widgets/video_end_content.dart'
    show VideoEndPanelContent;

/// Mounted only at terminal playback, not on pause, buffering or auto-advance.
/// The player remains behind this panel, at the same playback position.
class VideoEndPanel extends StatefulWidget {
  const VideoEndPanel({
    super.key,
    required this.heroTag,
    required this.bvid,
    this.fullscreen = false,
    required this.onReplay,
    required this.onShare,
    required this.onDismiss,
    required this.onBack,
    required this.onHome,
    required this.onMore,
  });

  final String heroTag;
  final String bvid;
  final bool fullscreen;
  final VoidCallback onReplay, onShare, onDismiss, onBack, onHome, onMore;

  @override
  State<VideoEndPanel> createState() => _VideoEndPanelState();
}

class _VideoEndPanelState extends State<VideoEndPanel> {
  late UgcIntroController _intro;
  RelatedController? _related;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(VideoEndPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.heroTag != widget.heroTag || oldWidget.bvid != widget.bvid) {
      _bind();
    }
  }

  void _bind() {
    _intro = Get.find<UgcIntroController>(tag: widget.heroTag);
    _related = null;
    if (!_intro.videoDetailCtr.showRelatedVideo) return;
    final id = widget.bvid;
    final related = RelatedController.forVideoTag(widget.heroTag, id);
    _related = related;
    // The detail tab may also observe this controller. Defer its notification
    // until neither view is building, and never query after leaving the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.bvid == id && identical(_related, related)) {
        related.relatedFor(id);
      }
    });
  }

  Future<void> _playRecommendation(HotVideoItemModel item) async {
    if (_opening) return;
    _opening = true;
    final from = widget.bvid;
    final fromCid = _intro.videoDetailCtr.cid.value;
    bool current() =>
        mounted &&
        widget.bvid == from &&
        _intro.videoDetailCtr.bvid == from &&
        _intro.videoDetailCtr.cid.value == fromCid &&
        ModalRoute.of(context)?.isCurrent != false;
    try {
      if (!current()) return;
      if (item.isPugv == true ||
          item.isLive == true ||
          (item.redirectUrl?.isNotEmpty ?? false)) {
        await pushVideoH(item);
      } else {
        final ok = await _intro.onChangeEpisode(
          BaseEpisodeItem(
            aid: item.aid,
            bvid: item.bvid,
            cid: item.cid,
            cover: item.cover,
            title: item.title,
          ),
          stillCurrent: current,
        );
        if (!ok && current()) SmartDialog.showToast('暂时无法播放这条推荐');
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final detail = _intro.videoDetail.value;
    final owner = detail.bvid == widget.bvid ? detail.owner : null;
    final related = _related;
    // Read the Rx value even before the deferred request so the list updates.
    final state = related?.loadingState.value;
    return VideoEndPanelContent(
      bvid: widget.bvid,
      fullscreen: widget.fullscreen,
      videoTitle: detail.bvid == widget.bvid ? detail.title : null,
      ownerName: owner?.name,
      ownerFace: owner?.face,
      onOwner: (owner?.mid ?? 0) > 0
          ? () => Get.toNamed(
              '/member?mid=${owner!.mid}&from_view_aid=${_intro.aid}',
            )
          : null,
      onReplay: widget.onReplay,
      onShare: widget.onShare,
      onDismiss: widget.onDismiss,
      onBack: widget.onBack,
      onHome: widget.onHome,
      onMore: widget.onMore,
      followButton: VideoEndFollowButton(controller: _intro, bvid: widget.bvid),
      interactionActions: VideoEndInteractionActions(
        controller: _intro,
        bvid: widget.bvid,
      ),
      onRecommendation: _playRecommendation,
      showRelated: related != null,
      recommendations: related?.bvid == widget.bvid && state != null
          ? state
          : LoadingState<List<HotVideoItemModel>?>.loading(),
      onRetry: () => related?.relatedFor(widget.bvid, refresh: true),
    );
  });
}
