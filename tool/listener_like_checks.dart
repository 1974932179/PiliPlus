import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/grpc/listener_archive_like.dart';
import 'package:fixnum/fixnum.dart';
import 'package:protobuf/protobuf.dart';

void main() {
  final video = PlayItem(itemType: 1, oid: Int64(42));
  final audio = PlayItem(itemType: 2, oid: Int64(42));
  ThumbUpReq thumb(PlayItem item, ThumbUpReq_ThumbType action) =>
      ThumbUpReq(item: item, action: action);
  void check(
    GeneratedMessage req,
    GeneratedMessage? reply,
    bool? liked, {
    int mid = 11,
  }) {
    final effect = confirmedListenerArchiveLike(mid, req, reply);
    if (liked == null
        ? effect != null
        : effect != (mid: mid, aid: 42, liked: liked)) {
      throw StateError('unexpected archive change for ${req.runtimeType}');
    }
  }

  final yes = thumb(video, ThumbUpReq_ThumbType.LIKE);
  final ok = ThumbUpResp();
  check(yes, ok, true);
  check(yes, ok, true, mid: 23);
  check(thumb(video, ThumbUpReq_ThumbType.CANCEL_LIKE), ok, false);
  check(thumb(video, ThumbUpReq_ThumbType.DISLIKE), ok, null);
  check(thumb(video, ThumbUpReq_ThumbType.CANCEL_DISLIKE), ok, null);
  check(yes, null, null);
  check(yes, CoinAddResp(), null);
  check(yes, ok, null, mid: 0);
  check(thumb(audio, ThumbUpReq_ThumbType.LIKE), ok, null);
  check(thumb(PlayItem(itemType: 1), ThumbUpReq_ThumbType.LIKE), ok, null);
  check(
    thumb(PlayItem(itemType: 1, oid: Int64(-1)), ThumbUpReq_ThumbType.LIKE),
    ok,
    null,
  );
  check(
    thumb(
      PlayItem(itemType: 1, oid: Int64(1) << 51),
      ThumbUpReq_ThumbType.LIKE,
    ),
    ok,
    null,
  );
  final triple = TripleLikeReq(item: video);
  check(triple, TripleLikeResp(thumbOk: true, coinOk: false), true);
  check(triple, TripleLikeResp(favOk: true, coinOk: true), null);
  check(triple, TripleLikeResp(thumbOk: false), null);
  check(triple, null, null);
  check(
    CoinAddReq(item: video, thumbUp: true),
    CoinAddResp(message: 'OK'),
    null,
  );
  check(CoinAddReq(item: video, thumbUp: false), CoinAddResp(), null);
  stdout.writeln(
    'PASS: listener video/archive actions, typed replies, account and ID guards',
  );
}
