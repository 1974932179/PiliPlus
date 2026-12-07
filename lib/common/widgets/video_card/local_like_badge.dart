import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:hive_ce/hive.dart' show BoxEvent;
import 'package:material_ui/material_ui.dart';

/// Local video marks shared by thumbnails and coverless list rows. Neither
/// showing a card nor reading its badges changes its playback history.
class LocalLikeBadge extends StatelessWidget {
  const LocalLikeBadge({super.key, this.bvid, this.aid, this.inline = false});

  final String? bvid;
  final int? aid;
  final bool inline;

  static LocalLikeBadge? forHistory(History h) => switch (h.archiveBvid) {
    final bvid? => LocalLikeBadge(bvid: bvid),
    null => null,
  };

  static LocalLikeBadge? forSpaceArchive(SpaceArchiveItem v) {
    if (v.isPgc == true ||
        v.isPugv == true ||
        (v.goto != null && v.goto != 'av')) {
      return null;
    }
    return LocalLikeBadge(
      bvid: v.bvid,
      aid: v.goto == 'av' && v.param != null ? int.tryParse(v.param!) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final videoId = IdUtils.resolveVideoBvid(bvid, aid);
    if (videoId == null) return const SizedBox.shrink();
    final badge = IgnorePointer(
      child: StreamBuilder<BoxEvent>(
        stream: Accounts.account.watch(),
        builder: (context, _) {
          final key = LocalLikeMarks.keyFor(Accounts.main.mid, videoId);
          if (key == null) return const SizedBox.shrink();
          return _VideoMarks(key: ValueKey(key), markKey: key);
        },
      ),
    );
    return inline ? badge : Positioned(top: 6, left: 7, right: 7, child: badge);
  }
}

class _VideoMarks extends StatefulWidget {
  const _VideoMarks({super.key, required this.markKey});

  final String markKey;

  @override
  State<_VideoMarks> createState() => _VideoMarksState();
}

class _VideoMarksState extends State<_VideoMarks> {
  late final _likes = GStorage.localLikeMarks;
  late final _watched = GStorage.localWatchMarks;
  late final _likeChanges = _likes.watch(widget.markKey);
  late final _watchChanges = _watched?.watch(widget.markKey);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BoxEvent>(
      stream: _likeChanges,
      builder: (context, _) => StreamBuilder<BoxEvent>(
        stream: _watchChanges,
        builder: (context, _) {
          final liked = _likes.contains(widget.markKey);
          final seen = _watched?.contains(widget.markKey) ?? false;
          if (!liked && !seen) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.topLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  if (liked)
                    const PBadge(text: '之前点过赞', isStack: false, size: .small),
                  if (seen)
                    const PBadge(
                      text: '看过',
                      type: .gray,
                      isStack: false,
                      size: .small,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
