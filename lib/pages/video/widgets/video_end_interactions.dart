import 'dart:math' as math;

import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

// A part/route can change between building an end card and receiving its tap.
bool _current(UgcIntroController controller, String bvid) =>
    controller.videoDetail.value.bvid == bvid &&
    !controller.isClosed &&
    controller.bvid == bvid;

class VideoEndFollowButton extends StatelessWidget {
  const VideoEndFollowButton({
    super.key,
    required this.controller,
    required this.bvid,
  });

  final UgcIntroController controller;
  final String bvid;

  @override
  Widget build(BuildContext context) => Obx(() {
    final detail = controller.videoDetail.value;
    final mid = detail.owner?.mid;
    if (!_current(controller, bvid) ||
        mid == null ||
        mid <= 0 ||
        mid == Accounts.main.mid ||
        detail.staff?.isNotEmpty == true) {
      return const SizedBox.shrink();
    }
    final attr = controller.followStatus.value.attribute ?? 0;
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: attr == 0 ? const Color(0xFFD94778) : Colors.white24,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(56, 28),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () {
        if (_current(controller, bvid) &&
            controller.videoDetail.value.owner?.mid == mid) {
          controller.actionRelationMod(context);
        }
      },
      child: Text(
        switch (attr) {
          1 => '悄悄关注',
          2 => '已关注',
          4 || 6 => '已互关',
          128 => '已拉黑',
          -10 => '特别关注',
          _ => '+ 关注',
        },
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
    );
  });
}

/// Same action widgets, account guards, dialogs and state as the intro panel.
/// The surrounding end-screen toolbar handles horizontal scrolling if needed.
class VideoEndInteractionActions extends StatelessWidget {
  const VideoEndInteractionActions({
    super.key,
    required this.controller,
    required this.bvid,
  });

  final UgcIntroController controller;
  final String bvid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: const Color(0xFFFF8DB3),
          outline: Colors.white70,
        ),
        textTheme: theme.textTheme.copyWith(
          labelSmall: theme.textTheme.labelSmall?.copyWith(fontSize: 11),
        ),
      ),
      child: Obx(() {
        if (!_current(controller, bvid) ||
            controller.videoDetail.value.stat == null) {
          return const SizedBox.shrink();
        }
        VoidCallback guard(VoidCallback action) => () {
          if (_current(controller, bvid)) action();
        };
        final labelSize = MediaQuery.textScalerOf(context).scale(11);
        return SizedBox(
          width: 4 * math.max(46.0, 3 * labelSize + 6),
          height: math.max(50.0, 28 + labelSize * 1.65),
          child: Row(
            children: [
              ActionItem(
                semanticsLabel: '点赞',
                text: '点赞',
                icon: const Icon(
                  FontAwesomeIcons.thumbsUp,
                  color: Colors.white,
                ),
                selectIcon: const Icon(FontAwesomeIcons.solidThumbsUp),
                selectStatus: controller.hasLike.value,
                onTap: guard(
                  () => controller.handleAction(controller.actionLikeVideo),
                ),
              ),
              ActionItem(
                semanticsLabel: '不喜欢',
                text: '不喜欢',
                icon: const Icon(
                  FontAwesomeIcons.thumbsDown,
                  color: Colors.white,
                ),
                selectIcon: const Icon(FontAwesomeIcons.solidThumbsDown),
                selectStatus: controller.hasDislike.value,
                onTap: guard(
                  () => controller.handleAction(controller.actionDislikeVideo),
                ),
              ),
              ActionItem(
                semanticsLabel: '投币',
                text: '投币',
                icon: const Icon(FontAwesomeIcons.b, color: Colors.white),
                selectIcon: const Icon(FontAwesomeIcons.b),
                selectStatus: controller.hasCoin,
                onTap: guard(controller.actionCoinVideo),
              ),
              ActionItem(
                semanticsLabel: '收藏',
                text: '收藏',
                icon: const Icon(FontAwesomeIcons.star, color: Colors.white),
                selectIcon: const Icon(FontAwesomeIcons.solidStar),
                selectStatus: controller.hasFav.value,
                onTap: guard(() => controller.showFavBottomSheet(context)),
                onLongPress: guard(
                  () =>
                      controller.showFavBottomSheet(context, isLongPress: true),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
