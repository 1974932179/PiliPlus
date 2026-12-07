import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:protobuf/protobuf.dart';

/// Only a successful, unambiguous archive reaction may change a video mark.
/// CoinAddResp contains a message, not a result for the optional like.
({int mid, int aid, bool liked})? confirmedListenerArchiveLike(
  int mid,
  GeneratedMessage request,
  GeneratedMessage? reply,
) {
  if (mid <= 0) return null;
  final PlayItem item;
  final bool liked;
  switch ((request, reply)) {
    case (ThumbUpReq(:final action, item: final target), ThumbUpResp()):
      if (action == ThumbUpReq_ThumbType.LIKE) {
        liked = true;
      } else if (action == ThumbUpReq_ThumbType.CANCEL_LIKE) {
        liked = false;
      } else {
        return null;
      }
      item = target;
    case (TripleLikeReq(item: final target), TripleLikeResp(thumbOk: true)):
      item = target;
      liked = true;
    default:
      return null;
  }
  final aid = item.oid.toInt();
  if (item.itemType != 1 || aid <= 0 || aid >= 1 << 51) return null;
  return (mid: mid, aid: aid, liked: liked);
}
